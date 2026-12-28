import SwiftUI
import AppKit

// Separate windows leave the menu bar clickable on both sides of the camera.
final class IslandPanel: NSPanel {
    override var canBecomeKey:Bool { false }
    override var canBecomeMain:Bool { false }
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?) -> NSRect { frameRect }
    init(rect:CGRect) {
        super.init(contentRect:rect,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        isMovable = false
        hidesOnDeactivate = false
        canHide = false
        isFloatingPanel = true
        isExcludedFromWindowsMenu = true
        acceptsMouseMovedEvents = true
        level = NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+2)
        collectionBehavior = [.canJoinAllSpaces,.canJoinAllApplications,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        animationBehavior = .none
    }
}
final class IslandHost<Content: View>: NSHostingView<Content> {
    var hover: ((Bool)->Void)?
    private var tracking:NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseEnteredAndExited,.inVisibleRect],owner:self,userInfo:nil)
        tracking = area
        addTrackingArea(area)
    }
    override func mouseEntered(with event:NSEvent) {
        if event.trackingArea === tracking { hover?(true) }
        else { super.mouseEntered(with:event) }
    }
    override func mouseExited(with event:NSEvent) {
        if event.trackingArea === tracking { hover?(false) }
        else { super.mouseExited(with:event) }
    }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
}

struct IslandItem: Identifiable {
    let app:LocalApp
    let icon:NSImage
    let running:Bool
    var id:String { app.id }
}

@MainActor final class IslandController: ObservableObject {
    @Published var state = IslandState()
    @Published var items:[IslandItem] = []
    private(set) var capPanel:IslandPanel?
    private(set) var trayPanel:IslandPanel?
    private var expandTask:Task<Void,Never>?
    private var closeTask:Task<Void,Never>?
    private var removeTask:Task<Void,Never>?
    private weak var desk:Desk?
    private var screen:NSScreen?
    private var observers:[NSObjectProtocol] = []
    private var layout:IslandLayout?

    static func geometry(_ screen:NSScreen,_ count:Int) -> IslandLayout {
        let inset = screen.safeAreaInsets.top
        let menuHeight = min(NSStatusBar.system.thickness,max(0,screen.frame.maxY-screen.visibleFrame.maxY))
        return IslandLayout(frame:screen.frame,menuHeight:menuHeight,safeTop:inset,
            leftEnd:screen.auxiliaryTopLeftArea?.maxX,rightStart:screen.auxiliaryTopRightArea?.minX,count:count)
    }
    func install(_ desk:Desk) {
        guard let screen = NSScreen.screens.first(where:{$0.safeAreaInsets.top > 0}) ?? NSScreen.screens.first else { return }
        let geo = Self.geometry(screen,0)
        if self.desk === desk, capPanel != nil, layout?.cap == geo.cap, layout?.cameraWidth == geo.cameraWidth {
            self.screen = screen
            keepVisible()
            return
        }
        stop()
        self.desk = desk
        self.screen = screen
        layout = geo
        let host = IslandHost(rootView:IslandCap(geo:geo).environmentObject(desk).environmentObject(self))
        host.hover = { [weak self] inside in self?.hover(cap:true,inside:inside) }
        host.sizingOptions = []
        let panel = IslandPanel(rect:geo.cap)
        panel.contentView = host
        panel.setFrame(geo.cap,display:true)
        capPanel = panel
        panel.orderFrontRegardless()
        let nc = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName:event,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.reload() }
            })
        }
        for event in [NSWorkspace.didActivateApplicationNotification,NSWorkspace.activeSpaceDidChangeNotification,NSWorkspace.screensDidWakeNotification] {
            observers.append(nc.addObserver(forName:event,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.keepVisible() }
            })
        }
    }
    // Leave visible panels and tracking areas in place through the entire swipe.
    // Recover an ordered-out panel without activating Stillroom or stealing focus.
    func keepVisible() {
        guard let capPanel else { return }
        if !capPanel.isVisible || !capPanel.isOnActiveSpace { capPanel.orderFrontRegardless() }
        if state.expanded, let trayPanel, !trayPanel.isVisible || !trayPanel.isOnActiveSpace {
            trayPanel.orderFrontRegardless()
        }
    }
    func stop() {
        expandTask?.cancel(); closeTask?.cancel(); removeTask?.cancel()
        for token in observers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        observers.removeAll()
        for panel in [capPanel,trayPanel] { panel?.orderOut(nil); panel?.contentView = nil }
        capPanel = nil; trayPanel = nil; layout = nil; screen = nil
        state = IslandState(); items.removeAll()
    }
    func hover(cap:Bool,inside:Bool) {
        if cap { state.overCap = inside } else { state.overTray = inside }
        closeTask?.cancel()
        if inside {
            if cap && !state.expanded && desk?.prefs.hoverToOpen == true {
                expandTask?.cancel()
                expandTask = Task { [weak self] in
                    try? await Task.sleep(for:.milliseconds(120))
                    guard !Task.isCancelled,let self,self.desk?.prefs.hoverToOpen == true,self.state.overCap,!self.state.expanded else { return }
                    self.expand()
                }
            }
        } else {
            if cap { expandTask?.cancel() }
            if state.canClose && state.expanded {
                closeTask = Task { [weak self] in
                    try? await Task.sleep(for:.milliseconds(340))
                    guard !Task.isCancelled,let self,self.state.canClose else { return }
                    self.dismiss()
                }
            }
        }
    }
    func click() {
        if state.expanded { dismiss() }
        else { expand() }
    }
    func toggle() {
        expandTask?.cancel(); closeTask?.cancel()
        if state.pinned { dismiss() }
        else {
            guard capPanel != nil else { return }
            if !state.expanded { expand() }
            state.togglePin()
        }
    }
    func expand() {
        guard capPanel != nil else { return }
        removeTask?.cancel()
        reload(force:true)
        trayPanel?.ignoresMouseEvents = false
        trayPanel?.orderFrontRegardless()
        state.expanded = true
    }
    func reload(force:Bool = false) {
        guard let desk, let screen, force || state.expanded else { return }
        var seen = Set<String>()
        var list = [IslandItem]()
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        func add(_ app:LocalApp) {
            guard !desk.prefs.hidden.contains(app.id), seen.insert(app.id).inserted,
                  app.url != Bundle.main.bundleURL else { return }
            let process = running.first { $0.bundleURL?.path == app.id }
            let image = process?.icon ?? NSWorkspace.shared.icon(forFile:app.id)
            list.append(IslandItem(app:app,icon:image,running:process != nil))
        }
        let limit = min(12,max(1,desk.prefs.shelfCount ?? 5))
        for path in desk.prefs.pins where list.count < limit {
            if let app = desk.apps.first(where:{$0.id == path}) { add(app) }
        }
        if desk.prefs.runningApps != false {
            for process in running where list.count < limit {
                if let url = process.bundleURL { add(LocalApp(url:url)) }
            }
        }
        let geo = Self.geometry(screen,list.count)
        items = Array(list.prefix(geo.slots))
        if trayPanel == nil || layout != geo {
            trayPanel?.orderOut(nil); trayPanel?.contentView = nil
            let host = IslandHost(rootView:IslandTray(geo:geo).environmentObject(desk).environmentObject(self))
            host.sizingOptions = []
            host.hover = { [weak self] inside in self?.hover(cap:false,inside:inside) }
            let panel = IslandPanel(rect:geo.tray)
            panel.contentView = host
            panel.setFrame(geo.tray,display:true)
            trayPanel = panel
            layout = geo
            if state.expanded { panel.orderFrontRegardless() }
        }
    }
    func dismiss() {
        expandTask?.cancel(); closeTask?.cancel(); removeTask?.cancel()
        state.dismiss()
        trayPanel?.ignoresMouseEvents = true
        removeTask = Task { [weak self] in
            try? await Task.sleep(for:.milliseconds(180))
            guard !Task.isCancelled,let self,!self.state.expanded else { return }
            self.trayPanel?.orderOut(nil)
        }
    }
    func perform(_ action:()->Void) {
        if !state.pinned { dismiss() }
        action()
    }
}

extension Desk {
    var islandTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = prefs.use24h
        return formatter.string(from: now)
    }
    var compactTime: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.dateFormat = prefs.military ? "HH:mm" : "h:mm"
        return formatter.string(from:now)
    }
    func updateShelf() {
        if shelf { island.install(self) } else { island.stop() }
    }
    var islandEnabled:Bool {
        get { prefs.islandEnabled ?? true }
        set {
            library.prefs.islandEnabled = newValue
            shelf = newValue
            updateShelf()
            save()
        }
    }
    func toggleIsland() {
        if !shelf || island.capPanel == nil { islandEnabled = true }
        island.toggle()
    }
}

private let mint = Color(hex:0xA2E5BE)
struct IslandCap: View {
    let geo:IslandLayout
    @EnvironmentObject var d:Desk
    @EnvironmentObject var island:IslandController
    var body:some View {
        let open = island.state.expanded
        let upper:CGFloat = geo.notched ? 0:10
        let lower:CGFloat = open ? 0:10
        let shape = UnevenRoundedRectangle(topLeadingRadius:upper,bottomLeadingRadius:lower,bottomTrailingRadius:lower,topTrailingRadius:upper)
        Button { island.click() } label: {
            HStack(spacing:0) {
                HStack(spacing:4) {
                    if !open { Image(systemName:"leaf.fill").foregroundStyle(mint).font(.system(size:12)) }
                    Image(systemName:island.state.pinned ? "pin.fill" : "chevron.down")
                        .rotationEffect(.degrees(open && !island.state.pinned ? 180:0))
                        .font(.system(size:open ? 12:8,weight:.semibold)).foregroundStyle(open ? mint:.white.opacity(0.7))
                }.frame(width:geo.side)
                Color.clear.frame(width:geo.cameraWidth)
                Group {
                    if open { Text(d.now,format:.dateTime.weekday(.abbreviated).day()) }
                    else if d.clock.running { Text(d.clock.time).foregroundStyle(mint) }
                    else { Text(d.compactTime) }
                }.monospacedDigit().font(.system(size:11,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.72).frame(width:geo.side-8).padding(.horizontal,4)
            }
            .frame(width:geo.cap.width,height:geo.cap.height).contentShape(Rectangle())
            .background(.black,in:shape)
        }.buttonStyle(.plain).foregroundStyle(.white).clipped()
            .help(d.islandTime).accessibilityValue(d.islandTime)
            .accessibilityLabel(open ? "Collapse Dynamic Island":"Open Dynamic Island")
            .animation(.easeOut(duration:0.16),value:open)
    }
}

struct IslandTool:View {
    let system:String
    let title:String
    var tint:Color = .white
    let action:()->Void
    @State private var over = false
    var body:some View {
        Button(action:action) {
            Image(systemName:system).font(.system(size:17,weight:.medium))
                .foregroundStyle(tint).frame(width:32,height:36).contentShape(Rectangle())
                .background(.white.opacity(over ? 0.15:0),in:RoundedRectangle(cornerRadius:11))
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
            .onHover { over = $0 }.animation(.easeOut(duration:0.12),value:over)
    }
}
struct IslandApp:View {
    let item:IslandItem
    @EnvironmentObject var d:Desk
    @EnvironmentObject var island:IslandController
    @State private var over = false
    var body:some View {
        Button {
            island.perform { d.launch(item.app) }
        } label: {
            VStack(spacing:2) {
                Image(nsImage:item.icon).resizable().interpolation(.high).frame(width:34,height:34)
                    .scaleEffect(over ? 1.14:1).offset(y:over ? -2:0)
                Circle().fill(item.running ? mint:Color.clear).frame(width:3,height:3)
            }.frame(width:42,height:46).contentShape(Rectangle())
        }.buttonStyle(.plain).help(item.app.name).accessibilityLabel(item.app.name)
            .onHover { over = $0 }.animation(.easeOut(duration:0.14),value:over)
    }
}
struct IslandTray:View {
    let geo:IslandLayout
    @EnvironmentObject var d:Desk
    @EnvironmentObject var island:IslandController
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        let open = island.state.expanded
        let shape = UnevenRoundedRectangle(topLeadingRadius:14,bottomLeadingRadius:24,bottomTrailingRadius:24,topTrailingRadius:14)
        HStack(spacing:0) {
            IslandTool(system:"leaf.fill",title:"Stillroom Home",tint:mint) { island.perform { d.showDesk(.home) } }
            IslandTool(system:"square.grid.2x2",title:"Applications") { island.perform { d.showDesk(.apps) } }
            if !island.items.isEmpty {
                Rectangle().fill(.white.opacity(0.22)).frame(width:1,height:24).padding(.horizontal,8)
                ForEach(island.items) { item in IslandApp(item:item) }
            }
            Spacer(minLength:3)
            Button { island.perform { d.showDesk(.focus) } } label:{
                Group {
                    if d.clock.running { Text(d.clock.time).foregroundStyle(mint) }
                    else { Text(d.islandTime) }
                }.font(.system(size:14,weight:.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).frame(width:78,height:36)
            }.buttonStyle(.plain).help("Focus timer")
            IslandTool(system:"slider.horizontal.3",title:"Island settings") { island.perform { d.panel = "Bars"; d.showDesk(.settings) } }
            IslandTool(system:"power",title:"Restore Mac appearance") { island.dismiss(); d.restoreDesktop() }
        }
        .padding(.horizontal,14).frame(width:geo.tray.width,height:geo.tray.height)
        .foregroundStyle(.white).background(.black,in:shape)
        .scaleEffect(x:open || reduce ? 1:geo.cap.width/geo.tray.width,y:open || reduce ? 1:0.05,anchor:.top)
        .opacity(open ? 1:0).animation(.easeOut(duration:open ? 0.21:0.15),value:open)
    }
}
