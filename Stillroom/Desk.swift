import SwiftUI
import AppKit
import AVFAudio
import UniformTypeIdentifiers

struct LocalApp: Identifiable {
    let url: URL
    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
    static func scan() -> [LocalApp] {
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities"]
        let files = roots
        let urls = files.flatMap { path in
            (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        } + [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        return urls.filter { $0.pathExtension == "app" && $0.lastPathComponent != "Stillroom.app" }
            .map { LocalApp(url: $0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

@MainActor final class Desk: ObservableObject {
    @Published var library = Library()
    @Published var section: SectionID = .home
    @Published var panel = "Mac Desktop"
    @Published var noteID: UUID?
    @Published var bookID: UUID?
    @Published var sketchID: UUID?
    @Published var pdf: CGPDFDocument?
    @Published var zoom = 1.0
    @Published var split = false
    @Published var drawing = false
    @Published var ink = "Graphite"
    @Published var clock = FocusClock()
    @Published var now = Date()
    @Published var breakLeft = 0
    @Published var blockedID:String?
    @Published var blockMessage = ""
    var lastBlock = Date.distantPast
    @Published var message: String?
    @Published var apps = LocalApp.scan()
    @Published var audio: AVAudioPlayer?
    @Published var track = ""
    @Published var quick = false
    let search = SearchController()
    @Published var searchShortcutActive = false
    @Published var wallpaperIssue:String?
    @Published var colorIssue:String?
    @Published var dockIssue:String?
    var dockCheck:Task<Void,Never>?
    let desktopImages = DesktopImages()
    private var hasOpened = false
    @Published var quiet = false
    @Published var quietStart: Date?
    let homeIcons = NSCache<NSString,NSImage>()
    var sessionWindow:SessionWindow?
    var quietPresentation:NSApplication.PresentationOptions = []
    @Published var filterOn = false
    @Published var displayID: Int?
    @Published var shelf = false
    let island = IslandController()
    @Published var wallpaper = false
    @Published var fullColor = false
    @Published var mono = false
    var wallpaperWindows = [DesktopPanel]()
    let colors = ScreenColors()
    let hardware = HardwareControl()
    let keys = DesktopKeys()
    @Published var originalFrame:NSRect?
    var priorPresentation:NSApplication.PresentationOptions = []
    var bypass = false
    private var screenLayout = NSScreen.screens.compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber }
    private var screenFrames = NSScreen.screens.map { $0.frame }
    private var activationObserver:NSObjectProtocol?
    func screensChanged() {
        let newIDs = NSScreen.screens.compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber }
        let frames = NSScreen.screens.map { $0.frame }
        // Space switches and Dock movement can change visibleFrame without a display change.
        guard newIDs != screenLayout || frames != screenFrames else { return }
        screenFrames = frames
        if newIDs != screenLayout {
            screenLayout = newIDs
            displayID = nil
            restoreDesktop()
            if shelf { updateShelf() }
        } else {
            if let window = sessionWindow, let screen = window.screen {
                window.setFrame(screen.frame,display:true)
            }
            if wallpaper || quiet { updateWallpaper() }
            if shelf { updateShelf() }
            if filterOn || fullColor || mono { updateFilter() }
        }
    }
    var filterWindows = [NSWindow]()
    var store: Store?
    private var lastBreak = Date()
    private var lastSaved = Date()
    private var tick: Timer?
    var prefs: Preferences { library.prefs }
    var theme: Look { prefs.theme(at: now) }
    var bookIndex: Int? { library.books.firstIndex { $0.id == bookID } }
    var noteIndex: Int? { library.notes.firstIndex { $0.id == noteID } }
    var sketchIndex: Int? { library.sketches.firstIndex { $0.id == sketchID } }

    init() {
        do {
            let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("Stillroom")
            let disk = try Store(at: root)
            library = try disk.read()
            store = disk
        } catch {
            message = "Local library unavailable. Saving is disabled to protect existing data. " + error.localizedDescription
        }
        section = prefs.start
        clock.reset(library.minutes)
        noteID = library.notes.first?.id
        sketchID = library.sketches.first?.id
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in
                self?.enforceLimits(count:false)
                self?.updateException()
                if NSApp.isActive { self?.refreshSearchShortcut() }
            }
        }
        if prefs.globalKeys == true { configureKeys(true) }
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
    }
    func save() {
        do {
            try store?.write(library); lastSaved = Date()
        }
        catch { message = "Could not save changes. " + error.localizedDescription }
    }
    func advance() {
        now = Date()
        if let start = quietStart, now.timeIntervalSince(start) >= 1.2 { quietStart = nil }
        let running = clock.running
        clock.refresh(now)
        enforceLimits(count:true)
        if running && !clock.running {
            if prefs.chime { NSSound.beep() }
            message = "Focus session complete. Take a moment to stretch."
        }
        if prefs.track && NSApp.isActive {
            if !Calendar.current.isDateInToday(library.usageDay) {
                library.usage = [:]; library.usageDay = now
            }
            library.usage[section.rawValue, default: 0] += 1
            if now.timeIntervalSince(lastSaved) > 30 { save() }
        }
        if !prefs.breaks && breakLeft == 0 { lastBreak = now }
        else if breakLeft > 0 { breakLeft -= 1; lastBreak = now }
        else if now.timeIntervalSince(lastBreak) >= Double(prefs.breakEvery * 60) {
            breakLeft = prefs.breakLength
            lastBreak = now
        }
    }
    func go(_ dest: SectionID) {
        if dest == .library && section == .library { closeBook() }
        section = dest
    }
    func newNote(_ text: String = "") {
        let note = Note(text: text)
        library.notes.insert(note, at: 0)
        noteID = note.id
        save()
    }
    func newSketch() {
        let sketch = Sketch(title: "Drawing " + String(library.sketches.count + 1))
        library.sketches.insert(sketch, at: 0)
        sketchID = sketch.id
        save()
    }
    func pick(_ types: [UTType], _ handler: (URL) throws -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let info = try url.resourceValues(forKeys: [.volumeIsLocalKey,.isUbiquitousItemKey,.isRegularFileKey])
            guard url.isFileURL, info.volumeIsLocal == true, info.isUbiquitousItem != true, info.isRegularFile == true else { throw ImportIssue.local }
            try handler(url)
        } catch { message = error.localizedDescription }
    }
    func importFile() {
        pick([.pdf,.plainText,UTType(filenameExtension:"md") ?? .text,.rtf]) { url in
            if url.pathExtension.lowercased() == "pdf" {
                guard let store else { return }
                let book = try store.addPDF(url)
                library.books.insert(book, at: 0)
                open(book)
            } else {
                let text: String
                if url.pathExtension.lowercased() == "rtf" {
                    text = try NSAttributedString(url: url, options: [.documentType:NSAttributedString.DocumentType.rtf], documentAttributes:nil).string
                } else { text = try String(contentsOf: url, encoding:.utf8) }
                newNote(text)
                section = .notes
            }
        }
    }
    func open(_ book: Book) {
        guard let store, let file = CGPDFDocument(store.file(book) as CFURL) else {
            message = "Could not open the local PDF."; return
        }
        pdf = file; bookID = book.id; section = .library; zoom = 1; drawing = false
        if let i = bookIndex {
            var current = library.books.remove(at:i)
            if !prefs.resume { current.page = 1 }
            library.books.insert(current, at:0)
            save()
        }
    }
    func closeBook() { bookID = nil; pdf = nil; split = false; drawing = false }
    func remove(_ book: Book) {
        guard let store else { return }
        do {
            try FileManager.default.removeItem(at:store.file(book))
            library.books.removeAll { $0.id == book.id }; save()
        } catch { message = error.localizedDescription }
    }
    func turn(_ delta: Int) {
        guard let i = bookIndex else { return }
        let b = library.books[i]
        library.books[i].page = min(b.pages,max(1,b.page + delta)); save()
    }
    func launch(_ item: LocalApp) {
        if let id = Bundle(url:item.url)?.bundleIdentifier, limits.enabled,
           let rule = limits.rules.first(where:{ $0.id == id }),
           let reason = rule.reason(at:Date(),focusing:clock.running) {
            blockedID = id; blockMessage = reason; showDesk(section); return
        }
        // Opening from search, an island shortcut or a desktop pin follows the same rules.
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == item.id }) {
            if running.isHidden { running.unhide() }
            if running.activate(options:[]) { return }
        }
        NSWorkspace.shared.openApplication(at: item.url, configuration:.init()) { _, error in
            if let error { Task { @MainActor in self.message = error.localizedDescription } }
        }
    }
    func loadTrack() {
        pick([.mp3,.wav,.aiff,.mpeg4Audio]) { url in
            let player = try AVAudioPlayer(contentsOf:url)
            guard player.prepareToPlay() else { throw CocoaError(.fileReadCorruptFile) }
            audio?.stop(); audio = player; track = url.lastPathComponent
        }
    }
    func opened() {
        if let session = sessionWindow {
            session.previous?.orderOut(nil)
            session.makeKeyAndOrderFront(nil)
            return
        }
        shelf = islandEnabled
        updateShelf()
        registerSearch()
        syncDesktopImages()
        guard !hasOpened else { return }
        hasOpened = true
        if prefs.startOnOpen == true {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.quiet else { return }
                self.toggleQuiet()
            }
        }
    }
    func restoreDesktop() {
        if quiet { restoreWindow() }
        if originalFrame != nil { setImmersive(false) }
        hardware.restore()
        island.dismiss()
        filterOn = false; fullColor = false; mono = false; wallpaper = false
        updateFilter(); updateWallpaper()
    }
    func level(_ path:WritableKeyPath<DisplayLevels,Double>) -> Binding<Double> {
        Binding(get:{ self.prefs.displayLevels[keyPath:path] },
                set:{ self.library.prefs.displayLevels[keyPath:path] = $0 })
    }
    var outputPreferences:Preferences {
        var output = prefs
        if quiet {
            let levels = prefs.displayLevels
            output.dim = levels.dim
            output.warmth = levels.warmth
            output.contrast = levels.contrast
        }
        return output
    }
    func updateFilter() {
        let output = outputPreferences
        let targets = NSScreen.screens.enumerated().filter { quiet || displayID == nil || $0.offset == displayID }
        let ids = targets.compactMap { ($0.element.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
        var needsTint = filterOn && !fullColor
        var status:String?
        if bypass || (!fullColor && !mono) { colors.restore() }
        else {
            // A failure in either service must not take down the other effect.
            do { try colors.change(screens:ids,prefs:output,color:fullColor,mono:mono) }
            catch {
                colors.restore()
                if mono && fullColor && (try? colors.change(screens:ids,prefs:output,color:false,mono:true)) != nil {
                    needsTint = true
                    status = "Grayscale is active. A screen tint is providing warmth and dimming."
                } else {
                    colors.restore()
                    if !fullColor || (try? colors.change(screens:ids,prefs:output,color:true,mono:false)) == nil {
                        colors.restore()
                        needsTint = fullColor || filterOn
                    }
                    status = mono ? "macOS could not enable grayscale. Check Accessibility → Display → Color Filters." : "Using screen tint because the display rejected color adjustments."
                }
            }
        }
        if colorIssue != status { colorIssue = status }
        let old = filterWindows
        filterWindows = []
        if needsTint && !bypass {
            for (_,screen) in targets {
                let window = old.first(where:{ $0.frame == screen.frame }) ??
                    TintWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
                window.isOpaque = false
                window.backgroundColor = .clear
                window.hasShadow = false
                window.animationBehavior = .none
                window.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.statusWindow))+1)
                window.ignoresMouseEvents = true
                window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
                let host = NSHostingView(rootView:Tint(dim:output.dim,warmth:output.warmth).ignoresSafeArea())
                host.sizingOptions = []
                window.contentView = host
                window.setFrame(screen.frame,display:true)
                if !window.isVisible { window.orderFrontRegardless() }
                filterWindows.append(window)
            }
        }
        for w in old where !filterWindows.contains(w) { w.orderOut(nil) }
    }
}

final class TintWindow:NSWindow {
    override var canBecomeKey:Bool { false }
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?) -> NSRect { frameRect }
}

private struct DeskWindowContent: View {
    @ObservedObject var desk:Desk
    var body: some View {
        ZStack {
            if desk.quiet {
                // The session owns the live view. Avoid a second copy behind it.
                desk.theme.base.frame(minWidth:900,minHeight:620)
            } else { Root().environmentObject(desk) }
        }.onAppear { desk.opened() }
        .onDisappear {
            if !desk.quiet {
                desk.search.stop(); desk.restoreDesktop(); desk.shelf = false; desk.island.stop(); desk.save()
            }
        }
    }
}

@main struct StillroomApp: App {
    private let desk = Desk()
    @AppStorage("showLeaf") private var showLeaf = true
    var body: some Scene {
        Window("Stillroom", id:"desk") {
            DeskWindowContent(desk:desk)
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.activeSpaceDidChangeNotification)) { _ in
                    desk.syncDesktopImages(spaceChanged:true)
                }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in desk.search.stop(); desk.restoreDesktop(); desk.shelf = false; desk.island.stop(); desk.save() }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.didChangeScreenParametersNotification)) { _ in desk.screensChanged() }
        }
        .defaultSize(width:1080, height:740)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("New Note") { desk.newNote(); desk.section = .notes }.keyboardShortcut("n")
                Button("Open Local File…") { desk.importFile() }.keyboardShortcut("o")
            }
            CommandGroup(replacing:.appSettings) {
                Button("Settings…") { desk.section = .settings }.keyboardShortcut(",")
            }
            CommandMenu("Navigate") {
                ForEach(Array(SectionID.allCases.enumerated()), id:\.offset) { i, dest in
                    Button(dest.rawValue) { desk.go(dest) }.keyboardShortcut(KeyEquivalent(Character(String(i+1))))
                }
                Button("Pin or Collapse Dynamic Island") { desk.toggleIsland() }.keyboardShortcut("j",modifiers:[.command,.option])
                Button("Apps and Tools") { desk.search.toggle(desk) }.keyboardShortcut("j")
                Button("Start or Restore Stillroom") { desk.toggleQuiet() }.keyboardShortcut("d",modifiers:[.command,.shift])
                Button("Quick Settings") { desk.quick.toggle() }.keyboardShortcut("k")
                Button("Restore Mac Appearance") { desk.restoreDesktop() }.keyboardShortcut("0",modifiers:[.command,.shift])
                Button("Toggle Focus Timer") { desk.clock.toggle(Date()) }.keyboardShortcut("f",modifiers:[.command,.shift])
            }
        }
        MenuBarExtra("Stillroom",systemImage:"leaf",isInserted:$showLeaf) {
            MenuItems().environmentObject(desk)
        }
    }
}

struct MenuItems: View {
    @EnvironmentObject var desk: Desk
    @Environment(\.openWindow) var open
    var body: some View {
        Button("Dynamic Island") { if !desk.quiet { open(id:"desk") }; DispatchQueue.main.async { desk.toggleIsland() } }
        Button("Open Stillroom") {
            if desk.quiet { desk.showDesk(.home) }
            else { open(id:"desk"); NSApp.activate(ignoringOtherApps:true) }
        }
        Button((desk.clock.running ? "Pause " : "Start ") + desk.clock.time) { desk.clock.toggle(Date()) }
        Button(desk.quiet ? "Restore Mac Appearance" : "Start Stillroom") {
            if !desk.quiet { open(id:"desk") }
            DispatchQueue.main.async { desk.toggleQuiet() }
        }
        if !desk.quiet { Button("Restore Mac Appearance") { desk.restoreDesktop() } }
        Divider()
        Button("Quit Stillroom") { NSApp.terminate(nil) }
    }
}

final class ScreenColors {
    private var original: Original?
    private var pipe: Pipe?
    private var helper: Process?
    func restore() {
        original?.restore()
        try? pipe?.fileHandleForWriting.write(contentsOf: Data("finished\n".utf8))
        try? pipe?.fileHandleForWriting.close()
        original = nil; pipe = nil; helper = nil
    }
    func change(screens:[UInt32],prefs:Preferences,color:Bool,mono:Bool) throws {
        let ids = color ? screens:[]
        if color && ids.isEmpty { throw ColorIssue() }
        if original?.ramps.map(\.id) != ids || (original?.gray != nil) != mono || helper?.isRunning != true {
            restore()
            if mono && (GrayMode.get == nil || GrayMode.set == nil) { throw ColorIssue() }
            let snapshot = Original(ramps:try ids.map { try Ramp($0) },gray:mono ? GrayMode.get?() : nil)
            let worker = Process(), input = Pipe(), output = Pipe()
            worker.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("StillroomRestore")
            worker.standardInput = input; worker.standardOutput = output
            try worker.run()
            var data = try JSONEncoder().encode(snapshot); data.append(10)
            try input.fileHandleForWriting.write(contentsOf:data)
            guard try output.fileHandleForReading.read(upToCount:1) == Data([1]) else { throw ColorIssue() }
            pipe = input; helper = worker; original = snapshot
        }
        if mono { GrayMode.set?(true); guard GrayMode.get?() == true else { throw ColorIssue() } }
        for ramp in original?.ramps ?? [] {
            guard ramp.apply(dim:prefs.dim,warmth:prefs.warmth,contrast:prefs.contrast) else { throw ColorIssue() }
        }
    }
}
