import AppKit
import SwiftUI

// A titled macOS window keeps its title bar inset and rounded frame even with
// the traffic lights hidden. Keep that window intact for Restore and put the
// session in a keyable, edge-to-edge window with ordinary app window stacking.
final class SessionWindow: NSWindow {
    private(set) weak var previous: NSWindow?
    weak var desk: Desk?
    private let previousAlpha:CGFloat
    private let previousIgnoredClicks:Bool
    private let previousExcluded:Bool
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?) -> NSRect { frameRect }
    override func performClose(_ sender: Any?) { desk?.restoreDesktop() }
    init(previous:NSWindow, screen:NSScreen, desk:Desk) {
        previousAlpha = previous.alphaValue
        previousIgnoredClicks = previous.ignoresMouseEvents
        previousExcluded = previous.isExcludedFromWindowsMenu
        super.init(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
        self.previous = previous
        self.desk = desk
        isReleasedWhenClosed = false
        isMovable = false
        hasShadow = false
        animationBehavior = .none
        backgroundColor = NSColor(desk.theme.base)
        let host = NSHostingView(rootView:Root().environmentObject(desk).ignoresSafeArea())
        host.sizingOptions = []
        contentView = host
        setFrame(screen.frame,display:false)
    }

    func presentDesktop() {
        guard let previous else { return }
        // The SwiftUI scene can be ordered forward again on app activation.
        // Keep it out of the way for the entire session, including that frame.
        previous.ignoresMouseEvents = true
        previous.alphaValue = 0
        previous.isExcludedFromWindowsMenu = true
        NotificationCenter.default.addObserver(self,selector:#selector(redirectFocus),
            name:NSWindow.didBecomeKeyNotification,object:previous)
        makeKeyAndOrderFront(nil)
        previous.orderOut(nil)
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps:true) }
    }

    @objc private func redirectFocus(_ notification:Notification) {
        // Finish AppKit's focus change before making a different window key.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.desk?.sessionWindow === self, let previous = self.previous else { return }
            if previous.isKeyWindow { self.makeKeyAndOrderFront(nil) }
            previous.orderOut(nil)
        }
    }

    func finishDesktop() {
        NotificationCenter.default.removeObserver(self,name:NSWindow.didBecomeKeyNotification,object:previous)
        if let previous {
            previous.ignoresMouseEvents = previousIgnoredClicks
            previous.isExcludedFromWindowsMenu = previousExcluded
            previous.alphaValue = previousAlpha
            if NSApp.isActive { previous.makeKeyAndOrderFront(nil) }
            else { previous.orderBack(nil) }
        }
        orderOut(nil)
        contentView = nil
    }
}

extension Desk {
    var mainDeskWindow:NSWindow? {
        sessionWindow ?? NSApp.windows.first { $0.title == "Stillroom" && !($0 is NSPanel) }
    }
    func showDesk(_ page:SectionID) {
        section = page
        if let w = mainDeskWindow {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        }
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps:true) }
    }

}

extension Desk {
    func toggleQuiet() {
        if quiet { restoreDesktop(); return }
        guard let window = mainDeskWindow, let screen = window.screen else { return }
        guard !window.styleMask.contains(.fullScreen) else {
            message = "Leave macOS full screen first, then start Stillroom."
            return
        }
        // Start should never request focus for the window it is about to hide.
        section = .home
        quietPresentation = NSApp.presentationOptions
        let session = SessionWindow(previous:window,screen:screen,desk:self)
        sessionWindow = session
        quiet = true
        applyDock()
        updateFilter()
        updateWallpaper()
        quietStart = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Date()
        session.presentDesktop()
    }
    func applyDock() {
        dockCheck?.cancel()
        dockIssue = nil
        guard quiet else { return }
        guard prefs.hideDockOnStart != false else {
            NSApp.presentationOptions = quietPresentation
            if let initial = hardware.saved.dock { hardware.setDock(initial != 0) }
            return
        }
        // Request auto-hide once, then let macOS manage Spaces. Never toggle during a swipe.
        if ScreenService.dockGet?() != 1 { hardware.setDock(true) }
        NSApp.presentationOptions = [.autoHideDock,.autoHideMenuBar]
        dockCheck = Task { [weak self] in
            try? await Task.sleep(for:.milliseconds(650))
            guard !Task.isCancelled, let self, self.quiet else { return }
            if ScreenService.dockGet?() != 1 {
                NSApp.presentationOptions = [.hideDock,.autoHideMenuBar]
                self.dockIssue = "macOS limited Dock hiding to Stillroom. The Dock may appear over other apps."
            }
        }
    }
    func restoreWindow() {
        guard quiet else { return }
        quiet = false
        dockCheck?.cancel()
        dockIssue = nil
        quietStart = nil
        search.close()
        NSApp.presentationOptions = quietPresentation
        let session = sessionWindow
        sessionWindow = nil
        session?.finishDesktop()
    }
}
