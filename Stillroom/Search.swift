import SwiftUI
import Carbon.HIToolbox

extension Desk {
    func registerSearch() {
        searchShortcutActive = search.register(self)
    }
    func refreshSearchShortcut() {
        guard prefs.searchShortcut != false, mainDeskWindow != nil else { return }
        if searchShortcutActive == SearchController.systemUsesCommandSpace { registerSearch() }
    }
}

// Keep the other app in front while typing. Only this panel receives search keystrokes.
final class SearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    weak var controller: SearchController?
    override func resignKey() {
        super.resignKey()
        if isVisible { controller?.close(self) }
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let controller {
            switch Int(event.keyCode) {
            case kVK_Escape: controller.close(); return
            case kVK_Space where event.modifierFlags.contains(.command): controller.close(); return
            case kVK_UpArrow: controller.move(-1); return
            case kVK_DownArrow: controller.move(1); return
            case kVK_ANSI_P where event.modifierFlags.contains(.command): controller.pinSelected(); return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

enum SearchItem:Identifiable {
    case app(LocalApp), tool(SectionID)
    var id:String {
        switch self { case .app(let app): app.id; case .tool(let page): page.id }
    }
    var title:String {
        switch self { case .app(let app): app.name; case .tool(let page): page.rawValue }
    }
}

@MainActor final class SearchController: ObservableObject {
    // Exclusive Carbon registration can succeed even when macOS also handles
    // Spotlight. Check its actual enabled shortcuts before claiming the key.
    static var systemUsesCommandSpace:Bool {
        var list:Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let shortcuts = list?.takeRetainedValue() as? [[String:Any]] else { return true }
        return shortcuts.contains {
            ($0["kHISymbolicHotKeyEnabled"] as? Bool) == true &&
            ($0["kHISymbolicHotKeyCode"] as? Int) == kVK_Space &&
            ($0["kHISymbolicHotKeyModifiers"] as? Int) == cmdKey
        }
    }
    weak var desk: Desk?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var panel: SearchPanel?
    private var outsideClick: Any?
    private var localClick: Any?
    private var switches = [NSObjectProtocol]()
    var isOpen: Bool { panel?.isVisible == true }
    @Published var query = "" { didSet { selection = nil } }
    @Published var selection: String?
    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
        ref = nil
        handler = nil
    }
    func stop() { unregister(); close() }
    func register(_ d: Desk) -> Bool {
        unregister()
        desk = d
        guard d.prefs.searchShortcut != false, !Self.systemUsesCommandSpace else { return false }
        var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _,event,context in
            guard let event,let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key) == noErr,
                key.signature == 0x53544c53 else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<SearchController>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                guard let desk = owner.desk, owner.ref != nil else { return }
                if SearchController.systemUsesCommandSpace { desk.registerSearch(); return }
                owner.toggle(desk)
            }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard result == noErr,
              RegisterEventHotKey(UInt32(kVK_Space),UInt32(cmdKey),EventHotKeyID(signature:0x53544c53,id:1),
                  GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&ref) == noErr else {
            unregister(); return false
        }
        return true
    }
    weak var field:NSTextField?
    func focus() {
        guard let panel, let field, panel.isVisible else { return }
        panel.makeFirstResponder(field)
    }
    // A nonactivating panel can sit over the already active app. Clicking that
    // app again doesn't necessarily send resignKey or an app activation.
    // Watch only mouse-downs while search is visible. Never consume the click.
    private func dismissOnOutsideClick(_ window:SearchPanel) {
        let buttons:NSEvent.EventTypeMask = [.leftMouseDown,.rightMouseDown,.otherMouseDown]
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching:buttons) { [weak self,weak window] _ in
            if let window { self?.close(window) }
        }
        localClick = NSEvent.addLocalMonitorForEvents(matching:buttons) { [weak self,weak window] event in
            if let window, event.window !== window, event.window?.parent !== window {
                self?.close(window)
            }
            return event
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            switches.append(center.addObserver(forName:name,object:nil,queue:.main) { [weak self,weak window] _ in
                Task { @MainActor in
                    if let window { self?.close(window) }
                }
            })
        }
    }
    func close(_ source:SearchPanel? = nil) {
        guard let window = panel, source == nil || source === window else { return }
        panel = nil
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        if let localClick { NSEvent.removeMonitor(localClick) }
        outsideClick = nil
        localClick = nil
        for token in switches { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        switches.removeAll()
        window.orderOut(nil)
        window.contentView = nil
    }
    func toggle(_ d: Desk) {
        if isOpen { close(); return }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        desk = d
        d.apps = LocalApp.scan()
        query = ""
        let area = screen.visibleFrame
        let size = NSSize(width:min(610,area.width-32),height:min(486,area.height-36))
        let frame = NSRect(x:floor(area.midX-size.width/2),y:floor(area.midY-size.height/2+min(46,(area.height-size.height)/3)),width:size.width,height:size.height)
        let window = SearchPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.controller = self
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.isMovable = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle]
        let host = NSHostingView(rootView:SearchView(search:self).environmentObject(d))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(frame,display:true)
        close()
        panel = window
        dismissOnOutsideClick(window)
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in self?.focus() }
    }
    var results: [SearchItem] {
        guard let desk else { return [] }
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let hidden = Set(desk.prefs.hidden)
        let pins = Set(desk.prefs.pins)
        let apps = desk.apps.filter { !hidden.contains($0.id) && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)) }
        let tools = SectionID.allCases.filter { $0 != .home && (q.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(q)) }
        let pinned = apps.filter { pins.contains($0.id) }.map(SearchItem.app)
        let other = apps.filter { !pins.contains($0.id) }.map(SearchItem.app)
        if q.isEmpty {
            let available = max(0, 5 - pinned.count)
            return pinned + Array(other.prefix(available)) + tools.map(SearchItem.tool) + Array(other.dropFirst(available))
        }
        return pinned + other + tools.map(SearchItem.tool)
    }
    func selected(_ list:[SearchItem]) -> SearchItem? { list.first(where: { $0.id == selection }) ?? list.first }
    func move(_ step:Int) {
        let list = results
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == selection } ?? 0
        selection = list[(i+step+list.count)%list.count].id
    }
    func pinSelected() {
        if case .app(let app) = selected(results) { pin(app) }
    }
    func pin(_ app:LocalApp) {
        guard let desk else { return }
        desk.library.prefs.togglePin(app.id)
        selection = app.id
        focus()
    }
    func open(_ item:SearchItem?) {
        guard isOpen, let item,let desk else { return }
        close()
        switch item {
        case .tool(let page): desk.showDesk(page)
        case .app(let app):
            desk.launch(app)
        }
    }
}

private struct SearchInput: NSViewRepresentable {
    let search: SearchController
    func makeCoordinator() -> Delegate { Delegate(search) }
    func makeNSView(context:Context) -> NSTextField {
        let field = NSTextField(string:"")
        field.placeholderString = "Find an app or tool"
        field.font = .systemFont(ofSize:22)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for:.horizontal)
        search.field = field
        DispatchQueue.main.async { [weak search] in search?.focus() }
        return field
    }
    func updateNSView(_ field:NSTextField, context:Context) {
        if field.stringValue != search.query { field.stringValue = search.query }
    }
    @MainActor final class Delegate:NSObject,NSTextFieldDelegate {
        let search:SearchController
        init(_ search: SearchController) { self.search = search }
        func controlTextDidChange(_ notification:Notification) {
            if let field = notification.object as? NSTextField { search.query = field.stringValue }
        }
        // NSTextField actions may also fire on focus changes. Only accept an explicit Return.
        func control(_ control:NSControl,textView:NSTextView,doCommandBy command:Selector) -> Bool {
            guard command == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText(),
                  let event = NSApp.currentEvent, event.type == .keyDown,
                  [kVK_Return,kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)),
                  !event.isARepeat, search.isOpen else { return false }
            search.open(search.selected(search.results))
            return true
        }
    }
}

struct SearchView:View {
    @EnvironmentObject var d: Desk
    @ObservedObject var search: SearchController

    var body:some View {
        let items = search.results
        let current = search.selected(items)
        VStack(spacing:0) {
            HStack(spacing:15) {
                Image(systemName:"magnifyingglass").font(.system(size:23,weight:.medium)).foregroundStyle(d.theme.accent)
                SearchInput(search:search).frame(height:34)
                Button { search.close() } label: {
                    Text("esc").font(.system(size:12,weight:.medium)).padding(.horizontal,8).padding(.vertical,4)
                        .background(d.theme.ink.opacity(0.07),in:RoundedRectangle(cornerRadius:6))
                }.help("Close search").accessibilityLabel("Close search")
            }.padding(.horizontal,24).frame(height:76)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing:3) {
                        if items.isEmpty {
                            VStack(spacing:12) {
                                Image(systemName:"magnifyingglass").font(.largeTitle)
                                Text("No matching apps or tools").font(.headline)
                            }.frame(maxWidth:.infinity).padding(.top,126).opacity(0.6)
                        }
                        ForEach(items) { item in
                            result(item,highlight:current?.id == item.id).id(item.id)
                        }
                    }.padding(10)
                }.onChange(of:search.selection) {
                    if let id = search.selection { reader.scrollTo(id) }
                }.onChange(of:search.query) {
                    if let id = items.first?.id { reader.scrollTo(id,anchor:.top) }
                }
            }
            Divider()
            HStack(spacing:6) {
                Image(systemName:"leaf.fill").foregroundStyle(d.theme.accent)
                Text("Stillroom").fontWeight(.medium)
                Spacer()
                Text("↑ ↓  Select").padding(.trailing,10)
                if case .app(let app) = current {
                    Text(d.prefs.pins.contains(app.id) ? "⌘P  Unpin":"⌘P  Pin").padding(.trailing,10)
                }
                Text("↩  Open")
            }.font(.system(size:12)).opacity(0.75).padding(.horizontal,20).frame(height:42)
        }.buttonStyle(.plain).foregroundStyle(d.theme.ink).tint(d.theme.accent)
            .background(d.theme.base).clipShape(RoundedRectangle(cornerRadius:24))
            .overlay { RoundedRectangle(cornerRadius:24).strokeBorder(d.theme.ink.opacity(0.14)) }
            .preferredColorScheme(d.theme == .night ? .dark:.light)

    }
    func result(_ item:SearchItem,highlight:Bool) -> some View {
        HStack(spacing:0) {
            Button { search.open(item) } label: {
                HStack(spacing:13) {
                    switch item {
                    case .app(let app):
                        if d.prefs.showIcons {
                            Image(nsImage:d.homeIcon(for:app)).resizable().frame(width:34,height:34)
                        }
                    case .tool(let tool):
                        Image(systemName:tool.icon).font(.system(size:17)).foregroundStyle(d.theme.accent)
                            .frame(width:34,height:34).background(d.theme.accent.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
                    }
                    Text(item.title).font(.system(size:15,weight:.medium)).lineLimit(1)
                    Spacer()
                    if case .tool = item { Text("Tool").font(.caption).opacity(0.55) }
                }.frame(height:48).contentShape(Rectangle())
            }
            if case .app(let app) = item {
                let pinned = d.prefs.pins.contains(app.id)
                Button { search.pin(app) } label: {
                    Image(systemName:pinned ? "pin.fill":"pin").font(.system(size:14,weight:.medium))
                        .foregroundStyle(pinned ? d.theme.accent:d.theme.ink.opacity(0.6))
                        .frame(width:32,height:30).background(d.theme.accent.opacity(pinned ? 0.13:0.045),in:RoundedRectangle(cornerRadius:9))
                }.help(pinned ? "Unpin from Home and Island":"Pin to Home and Island")
                    .accessibilityLabel((pinned ? "Unpin ":"Pin ")+app.name)
            }
        }.padding(.horizontal,12).background(d.theme.accent.opacity(highlight ? 0.12:0),in:RoundedRectangle(cornerRadius:12))
    }
}
