import AppKit
import SwiftUI

struct LockPlan {
    let frames: [CGRect]
    let duration: TimeInterval

    init(screens: [CGRect], reduceMotion: Bool) {
        // A mirrored display can have the same frame. Preserve negative origins
        // for screens to the left of, or below, the primary display.
        var distinct = [CGRect]()
        if !reduceMotion {
            for frame in screens where !frame.isEmpty && !distinct.contains(frame) {
                distinct.append(frame)
            }
        }
        frames = distinct
        duration = frames.isEmpty ? 0 : 0.28
    }
}

private final class LockWallpaperPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    init<Content: View>(frame: CGRect, wallpaper: Content) {
        super.init(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isReleasedWhenClosed = false
        animationBehavior = .none
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        let host = NSHostingView(rootView:wallpaper.ignoresSafeArea().accessibilityHidden(true))
        host.sizingOptions = []
        contentView = host
        setFrame(frame,display:false)
        alphaValue = 0
    }
}

// The panels only draw the transition. macOS owns locking and authentication.
@MainActor final class ScreenLock: NSObject {
    private typealias LockNow = @convention(c) () -> OSStatus
    private static let lockNow: LockNow? = {
        guard let login = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/A/login",RTLD_LAZY | RTLD_LOCAL),
              let symbol = dlsym(login,"SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(symbol,to:LockNow.self)
    }()
    private var panels = [LockWallpaperPanel]()
    private var handoff: Task<Void,Never>?
    var onChange: ((Bool) -> Void)?
    var onFailure: (() -> Void)?

    override init() {
        super.init()
        let center = DistributedNotificationCenter.default()
        center.addObserver(self,selector:#selector(didLock(_:)),name:.init("com.apple.screenIsLocked"),object:nil,
                           suspensionBehavior:.deliverImmediately)
        center.addObserver(self,selector:#selector(didUnlock(_:)),name:.init("com.apple.screenIsUnlocked"),object:nil,
                           suspensionBehavior:.deliverImmediately)
    }

    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    func request<Content: View>(@ViewBuilder wallpaper: () -> Content) {
        guard handoff == nil else { return }
        guard let lock = Self.lockNow else { onFailure?(); return }
        let plan = LockPlan(screens:NSScreen.screens.map(\.frame),
                            reduceMotion:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if !plan.frames.isEmpty {
            let scene = wallpaper()
            panels = plan.frames.map { LockWallpaperPanel(frame:$0,wallpaper:scene) }
            for panel in panels { panel.orderFrontRegardless() }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = plan.duration
                context.timingFunction = CAMediaTimingFunction(name:.easeInEaseOut)
                for panel in panels { panel.animator().alphaValue = 1 }
            }
        }
        handoff = Task { [weak self] in
            if plan.duration > 0 { try? await Task.sleep(for:.seconds(plan.duration)) }
            guard !Task.isCancelled, let self else { return }
            guard lock() == noErr else { self.failed(); return }
            // Never leave the artwork covering an unlocked desktop if macOS
            // accepts the request but doesn't switch to the secure screen.
            try? await Task.sleep(for:.seconds(1))
            guard !Task.isCancelled else { return }
            if Self.systemLocked { self.locked() }
            else { self.failed() }
        }
    }

    static var systemLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String:Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    private func clear() {
        handoff?.cancel()
        handoff = nil
        for panel in panels {
            panel.orderOut(nil)
            panel.contentView = nil
        }
        panels.removeAll()
    }

    private func failed() {
        clear()
        onFailure?()
    }

    @objc private func didLock(_ notification: Notification) {
        // A distributed notification alone isn't confirmation from the session.
        if Self.systemLocked { locked() }
    }

    private func locked() {
        clear()
        onChange?(true)
    }

    @objc private func didUnlock(_ notification: Notification) {
        if handoff == nil && !Self.systemLocked { onChange?(false) }
    }
}
