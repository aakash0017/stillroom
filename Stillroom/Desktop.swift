import AppKit
import SwiftUI

// A titled macOS window keeps its title bar inset and rounded frame even with
// the traffic lights hidden. Keep that window intact for Restore and put the
// session in a keyable, edge-to-edge window with ordinary app window stacking.
final class SessionWindow: NSWindow {
    weak var previous: NSWindow?
    weak var desk: Desk?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?) -> NSRect { frameRect }
    override func performClose(_ sender: Any?) { desk?.restoreDesktop() }
    init(previous:NSWindow, screen:NSScreen, desk:Desk) {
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
}

extension Desk {
    var mainDeskWindow:NSWindow? {
        sessionWindow ?? NSApp.windows.first { $0.title == "Stillroom" && !($0 is NSPanel) }
    }
    func showDesk(_ page:SectionID) {
        section = page
        if let w = mainDeskWindow {
            w.deminiaturize(nil)
            w.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps:true)
    }

}

import Carbon.HIToolbox
import CoreAudio
import AudioToolbox

// Register only these shortcuts. No keyboard event tap or input recording.
@MainActor final class DesktopKeys {
    private var refs = [EventHotKeyRef]()
    private var handler:EventHandlerRef?
    weak var desk:Desk?
    func stop() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs = []
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
    func start(_ desk:Desk) -> Bool {
        stop()
        self.desk = desk
        var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _,event,context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key) == noErr,
                  key.signature == 0x5354524D else { return OSStatus(eventNotHandledErr) }
            let object = Unmanaged<DesktopKeys>.fromOpaque(context).takeUnretainedValue()
            let action = key.id
            Task { @MainActor in object.invoke(action) }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard result == noErr else { return false }
        for (i,key) in [kVK_ANSI_H,kVK_ANSI_0,kVK_ANSI_LeftBracket,kVK_ANSI_RightBracket].enumerated() {
            var ref:EventHotKeyRef?
            let tag = EventHotKeyID(signature:0x5354524D,id:UInt32(i))
            guard RegisterEventHotKey(UInt32(key),UInt32(controlKey | optionKey),tag,GetApplicationEventTarget(),0,&ref) == noErr, let ref else {
                stop(); return false
            }
            refs.append(ref)
        }
        return true
    }
    func invoke(_ action:UInt32) {
        guard let desk else { return }
        switch action {
        case 0: desk.showDesk(.home)
        case 1: desk.restoreDesktop()
        default:
            let id = CGMainDisplayID()
            if let value = ScreenService.brightness(id) {
                desk.hardware.setBrightness(id,Double(value)+(action == 2 ? -0.05:0.05))
            } else { desk.panel = "Hardware"; desk.showDesk(.settings) }
        }
    }
}

enum SystemSound {
    static func device() -> AudioDeviceID? {
        var id:AudioDeviceID = 0
        var size = UInt32(MemoryLayout.size(ofValue:id))
        var address = AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDefaultOutputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&address,0,nil,&size,&id) == noErr && id != 0 ? id : nil
    }
    static func volume(set:Float? = nil) -> Float? {
        guard let id = device() else { return nil }
        var address = AudioObjectPropertyAddress(mSelector:kAudioHardwareServiceDeviceProperty_VirtualMainVolume,mScope:kAudioDevicePropertyScopeOutput,mElement:kAudioObjectPropertyElementMain)
        var allowed:DarwinBoolean = false
        guard AudioObjectIsPropertySettable(id,&address,&allowed) == noErr, allowed.boolValue else { return nil }
        var value = set ?? Float(0)
        var size = UInt32(MemoryLayout.size(ofValue:value))
        if set != nil, AudioObjectSetPropertyData(id,&address,0,nil,size,&value) != noErr { return nil }
        return AudioObjectGetPropertyData(id,&address,0,nil,&size,&value) == noErr ? value:nil
    }
}

extension Desk {
    func configureKeys(_ on:Bool) {
        if on && !keys.start(self) {
            message = "Could not register the shortcuts. Another app may already use one of them."
            library.prefs.globalKeys = false
        } else {
            if !on { keys.stop() }
            library.prefs.globalKeys = on
        }
        save()
    }
    func setImmersive(_ enabled:Bool) {
        guard let window = NSApp.windows.first(where:{ $0.title == "Stillroom" && !($0 is NSPanel) }) else { return }
        if enabled {
            guard let screen = window.screen,!window.styleMask.contains(.fullScreen), originalFrame == nil else { return }
            originalFrame = window.frame
            priorPresentation = NSApp.presentationOptions
            NSApp.presentationOptions = [.autoHideDock,.autoHideMenuBar]
            window.setFrame(screen.frame,display:true,animate:!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        } else if let originalFrame {
            NSApp.presentationOptions = priorPresentation
            window.setFrame(originalFrame,display:true,animate:!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            self.originalFrame = nil
        }
    }
    func updateException() {
        let current = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let pause = prefs.exceptions?.contains(current) == true
        guard pause != bypass else { return }
        bypass = pause; updateFilter()
    }
}

struct WorkspacePanel: View {
    @EnvironmentObject var d:Desk
    @State var apps = [LocalApp]()
    @State var volume = SystemSound.volume()
    var body:some View {
        Section("Workspace") {
            Toggle("Fill the screen and auto-hide the menu bar and Dock in Stillroom",isOn:Binding(get:{d.originalFrame != nil},set:{d.setImmersive($0)})).disabled(d.quiet)
            Toggle("Dynamic Island",isOn:$d.islandEnabled)
            Button("Customize Dynamic Island") { d.panel = "Bars" }
            Button("Restore Mac appearance") { d.restoreDesktop() }
        }
        Section("Shortcuts in any app") {
            Toggle("Enable global shortcuts",isOn:Binding(get:{d.prefs.globalKeys == true},set:{ d.configureKeys($0) }))
            LabeledContent("Show Stillroom",value:"⌃⌥H")
            LabeledContent("Restore Mac appearance",value:"⌃⌥0")
            LabeledContent("Main display backlight",value:"⌃⌥[   ⌃⌥]")
        }
        Section("Original colors for selected apps") {
            Text("Pause the color profile, monochrome and tint when a selected application is in front. Hardware controls stay as set.").foregroundStyle(.secondary)
            Menu("Add exception") {
                ForEach(apps) { app in
                    if let id = Bundle(url:app.url)?.bundleIdentifier, !(d.prefs.exceptions ?? []).contains(id) {
                        Button(app.name) { d.library.prefs.exceptions = (d.prefs.exceptions ?? []) + [id] }
                    }
                }
            }
            ForEach(d.prefs.exceptions ?? [],id:\.self) { id in
                HStack {
                    Text(apps.first { Bundle(url:$0.url)?.bundleIdentifier == id }?.name ?? id)
                    Spacer()
                    Button("Remove") { d.library.prefs.exceptions?.removeAll { $0 == id }; d.updateException() }
                }
            }
        }.onAppear { apps = d.apps }
        Section("Mac controls") {
            if let level = volume {
                Slider(value:Binding(get:{level},set:{ volume = SystemSound.volume(set:$0) }),in:0...1) { Text("System output") }
            }
            Text("Volume changes stay in effect after quitting. Network and Focus settings open in macOS.").font(.callout).foregroundStyle(.secondary)
            HStack {
                ForEach(["Wi-Fi","Bluetooth","Focus","Notifications"],id:\.self) { name in
                    Button(name) {
                        let panel = ["Wi-Fi":"com.apple.wifi-settings-extension","Bluetooth":"com.apple.BluetoothSettings","Focus":"com.apple.Focus-Settings.extension","Notifications":"com.apple.Notifications-Settings.extension"][name]!
                        if let url = URL(string:"x-apple.systempreferences:"+panel) { NSWorkspace.shared.open(url) }
                    }
                }
            }
        }
    }
}

extension Desk {
    func toggleQuiet() {
        if quiet { restoreDesktop(); return }
        showDesk(.home)
        guard let window = mainDeskWindow, let screen = window.screen else { return }
        guard !window.styleMask.contains(.fullScreen) else {
            message = "Leave macOS full screen first, then start Stillroom."
            return
        }
        island.dismiss()
        quietPresentation = NSApp.presentationOptions
        let session = SessionWindow(previous:window,screen:screen,desk:self)
        sessionWindow = session
        quiet = true
        applyDock()
        // One session controls all displays. Keep the user's prior display selection for later.
        filterOn = false
        fullColor = true
        mono = prefs.grayscaleOnStart != false
        updateFilter()
        updateWallpaper()
        quietStart = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Date()
        session.makeKeyAndOrderFront(nil)
        window.orderOut(nil)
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
        if NSApp.isActive { session?.previous?.makeKeyAndOrderFront(nil) }
        else { session?.previous?.orderBack(nil) }
        session?.orderOut(nil)
        session?.contentView = nil
    }
}
