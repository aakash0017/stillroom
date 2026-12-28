import SwiftUI
import AppKit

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
    @Published var settings = AppSettings() {
        didSet {
            // The display must follow changes even when the desktop is behind
            // another app and SwiftUI isn't refreshing the Home view.
            if quiet && oldValue.prefs.displayProfile(at:now) != displayProfile { updateFilter() }
        }
    }
    let notebook = Notebook()
    @Published var section: SectionID = .home
    @Published var panel = SettingsPage.theme
    @Published var now = Date()
    @Published var message: String?
    @Published var apps = LocalApp.scan()
    let search = SearchController()
    @Published var searchShortcutActive = false
    @Published var wallpaperIssue:String?
    @Published var colorIssue:String?
    @Published var dockIssue:String?
    var dockCheck:Task<Void,Never>?
    let desktopImages = DesktopImages()
    var spaceSync: Task<Void,Never>?
    private var spaceObserver: NSObjectProtocol?
    let screenLock = ScreenLock()
    @Published private(set) var screenLocked = false
    private var hasOpened = false
    @Published var quiet = false
    @Published var quietStart: Date?
    let homeIcons = NSCache<NSString,NSImage>()
    var sessionWindow:SessionWindow?
    var quietPresentation:NSApplication.PresentationOptions = []
    var displayProfile:DisplayProfile { prefs.displayProfile(at:now) }
    var mono:Bool { quiet && displayProfile.grayscale }
    var wallpaperWindows = [DesktopPanel]()
    let colors = ScreenColors()
    let hardware = HardwareControl()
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
            restoreDesktop()
        } else {
            if let window = sessionWindow, let screen = window.screen {
                window.setFrame(screen.frame,display:true)
            }
            if quiet { updateWallpaper() }
            if quiet { updateFilter() }
        }
    }
    var filterWindows = [NSWindow]()
    var store: Store?
    private var tick: Timer?
    var prefs: Preferences { settings.prefs }
    var theme: Look { prefs.theme(at: now) }

    init() {
        do {
            let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("Stillroom")
            let disk = try Store(at: root)
            settings = try disk.read()
            settings.prefs.migrateDisplayLevels(at:now)
            store = disk
            do { try notebook.load(disk) }
            catch { message = "Stillroom couldn’t load your notes. Editing is disabled to protect the saved copy." }
        } catch {
            message = "Local settings unavailable. Saving is disabled to protect existing data. " + error.localizedDescription
        }
        section = prefs.start
        screenLock.onChange = { [weak self] locked in self?.lockStateChanged(locked) }
        screenLock.onFailure = { [weak self] in
            self?.showDesk(.home)
            self?.message = "Stillroom couldn’t confirm that your Mac locked. Press Control–Command–Q to lock it now."
        }
        // The original SwiftUI scene is hidden during a session. Keep observing
        // Space changes even when another app is frontmost.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.activeSpaceDidChangeNotification,
                                                                          object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.spaceChanged() }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in
                if NSApp.isActive { self?.refreshSearchShortcut() }
            }
        }
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
    }
    func newNote() {
        guard notebook.available else { return }
        notebook.create()
        section = .notes
    }
    func save() {
        do {
            try store?.write(settings)
        }
        catch { message = "Could not save changes. " + error.localizedDescription }
    }
    func advance(to date:Date = Date(),reapplyDisplay:Bool = false) {
        let previous = theme
        now = date
        if quiet && (reapplyDisplay || previous != theme) { updateFilter() }
        if let start = quietStart, now.timeIntervalSince(start) >= 1.2 { quietStart = nil }
        if screenLocked && !ScreenLock.systemLocked { lockStateChanged(false) }
    }
    func lockMac() {
        guard quiet, !screenLocked else { return }
        search.close()
        if prefs.nativeWallpaper != false {
            spaceSync?.cancel()
            syncDesktopImages(reconcile:true)
        }
        screenLock.request {
            LockWallpaper(look:theme,scene:prefs.scene,image:today.flatMap { DailyGallery.shared.image(for:$0) })
        }
    }
    private func lockStateChanged(_ locked:Bool) {
        guard screenLocked != locked else { return }
        screenLocked = locked
        if locked {
            search.close()
            // A hardware lock can arrive before the Space-change debounce.
            if quiet && prefs.nativeWallpaper != false { syncDesktopImages(reconcile:true) }
        } else if quiet {
            updateFilter()
            spaceChanged()
        }
    }
    func launch(_ item: LocalApp) {
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == item.id }) {
            if running.isHidden { running.unhide() }
            if running.activate(options:[]) { return }
        }
        NSWorkspace.shared.openApplication(at: item.url, configuration:.init()) { _, error in
            if let error { Task { @MainActor in self.message = error.localizedDescription } }
        }
    }
    func opened() {
        if let session = sessionWindow {
            session.previous?.orderOut(nil)
            session.makeKeyAndOrderFront(nil)
            return
        }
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
        hardware.restore()
        updateFilter(); updateWallpaper()
    }
    func level(_ path:WritableKeyPath<DisplayLevels,Double>) -> Binding<Double> {
        Binding(get:{ self.displayProfile.levels[keyPath:path] },set:{ value in
            let selected = self.theme
            self.settings.prefs[levelsFor:selected][keyPath:path] = value
        })
    }
    func updateFilter() {
        let output = displayProfile
        let targets = NSScreen.screens
        let ids = targets.compactMap { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
        var needsTint = false
        var status:String?
        if !quiet { colors.restore() }
        else {
            // A failure in either service must not take down the other effect.
            do { try colors.change(screens:ids,profile:output,color:true,mono:mono) }
            catch {
                colors.restore()
                if mono && (try? colors.change(screens:ids,profile:output,color:false,mono:true)) != nil {
                    needsTint = true
                    status = "This display uses a screen overlay for tint and brightness. Contrast is unavailable."
                } else {
                    colors.restore()
                    if !mono || (try? colors.change(screens:ids,profile:output,color:true,mono:false)) == nil {
                        colors.restore()
                        needsTint = true
                    }
                    status = mono ? "macOS could not enable grayscale." : ""
                    if needsTint { status = (mono ? "Grayscale is unavailable. " : "") + "Using a screen overlay for tint and brightness. Contrast is unavailable." }
                }
            }
        }
        if colorIssue != status { colorIssue = status }
        let old = filterWindows
        filterWindows = []
        if needsTint {
            for screen in targets {
                let window = old.first(where:{ $0.frame == screen.frame }) ??
                    TintWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
                window.isOpaque = false
                window.backgroundColor = .clear
                window.hasShadow = false
                window.animationBehavior = .none
                window.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.statusWindow))+1)
                window.ignoresMouseEvents = true
                window.collectionBehavior = [.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary,.ignoresCycle,.stationary]
                let host = NSHostingView(rootView:Tint(profile:output).ignoresSafeArea())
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
                desk.search.stop(); desk.restoreDesktop(); desk.notebook.flush(); desk.save()
            }
        }
    }
}

@main struct StillroomApp: App {
    private let desk = Desk()
    var body: some Scene {
        Window("Stillroom", id:"desk") {
            DeskWindowContent(desk:desk)
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.screensDidWakeNotification)) { _ in
                    desk.advance(reapplyDisplay:true)
                }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in desk.search.stop(); desk.restoreDesktop(); desk.notebook.flush(); desk.save() }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.didChangeScreenParametersNotification)) { _ in desk.screensChanged() }
        }
        .defaultSize(width:1080, height:740)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("New Note") { desk.newNote() }.keyboardShortcut("n")
            }
            CommandGroup(replacing:.appSettings) {
                Button("Settings…") { desk.section = .settings }.keyboardShortcut(",")
            }
            CommandMenu("Navigate") {
                ForEach(Array(SectionID.allCases.enumerated()), id:\.offset) { i, dest in
                    Button(dest.rawValue) { desk.section = dest }.keyboardShortcut(KeyEquivalent(Character(String(i+1))))
                }
                Button("Apps and Tools") { desk.search.toggle(desk) }.keyboardShortcut("j")
                Button("Start or Restore Stillroom") { desk.toggleQuiet() }.keyboardShortcut("d",modifiers:[.command,.shift])
                Button("Restore Mac Appearance") { desk.restoreDesktop() }.keyboardShortcut("0",modifiers:[.command,.shift])
            }
        }
        MenuBarExtra("Stillroom",systemImage:"leaf") {
            MenuItems().environmentObject(desk)
        }
    }
}

struct MenuItems: View {
    @EnvironmentObject var desk: Desk
    @Environment(\.openWindow) var open
    var body: some View {
        Button("Open Stillroom") {
            if desk.quiet { desk.showDesk(.home) }
            else { open(id:"desk"); NSApp.activate(ignoringOtherApps:true) }
        }
        Button(desk.quiet ? "Restore Mac Appearance" : "Start Stillroom") {
            if !desk.quiet { open(id:"desk") }
            DispatchQueue.main.async { desk.toggleQuiet() }
        }
        if desk.quiet { Button("Lock Screen") { desk.lockMac() } }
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
    func change(screens:[UInt32],profile:DisplayProfile,color:Bool,mono:Bool) throws {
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
            let requested = profile.curves(from:ramp.samples)
            guard ramp.apply(requested) else { throw ColorIssue() }
            let measured = try Ramp(ramp.id)
            guard DisplayProfile.matches(measured.samples,requested) else { throw ColorIssue() }
        }
    }
}
