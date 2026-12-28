import SwiftUI

// The saved state reaches a second local process before any temporary setting is changed.
@MainActor final class HardwareControl:ObservableObject {
    private(set) var saved = HardwareState()
    private var worker:Process?
    private var pipe:Pipe?
    private var reply:Pipe?
    @Published var accessible:[ScreenService.Feature:Bool] = [:]
    func checkDrivers() {
        for feature in ScreenService.Feature.allCases where accessible[feature] == nil {
            accessible[feature] = ScreenService.writable(feature)
        }
    }
    @Published var issue:String?
    @Published var trial:UInt32?
    @Published var revision = 0
    private var timer:Timer?
    private var previousRate:Int32?
    private var firstTrial = false
    private func protect(_ next:HardwareState) throws {
        if worker?.isRunning != true {
            let process = Process(), p = Pipe(), ready = Pipe()
            process.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("StillroomRestore")
            process.arguments = ["hardware"]
            process.standardInput = p; process.standardOutput = ready
            try process.run()
            worker = process; pipe = p; reply = ready
        }
        var line = try JSONEncoder().encode(next); line.append(10)
        try pipe?.fileHandleForWriting.write(contentsOf:line)
        guard try reply?.fileHandleForReading.read(upToCount:1) == Data([1]) else {
            throw DeviceError("The recovery helper could not start. No new changes were applied.")
        }
        saved = next
        revision += 1
    }
    func restore() {
        timer?.invalidate(); trial = nil
        guard !saved.empty || worker != nil else { return }
        let done = saved.restore()
        if done {
            try? pipe?.fileHandleForWriting.write(contentsOf:Data("finished\n".utf8))
            saved = HardwareState()
            issue = nil
        } else {
            issue = "Some controls could not be restored. Check Displays and Desktop & Dock in System Settings."
        }
        try? pipe?.fileHandleForWriting.close()
        worker = nil; pipe = nil; reply = nil; revision += 1
    }
    func setBrightness(_ id:UInt32,_ level:Double) {
        do {
            guard let prior = ScreenService.brightness(id) else { throw DeviceError("This display does not report hardware brightness.") }
            var next = saved
            if next.lights[id] == nil || worker?.isRunning != true { next.lights[id] = next.lights[id] ?? prior; try protect(next) }
            guard ScreenService.write?(id,Float(max(0.05,min(level,1)))) == 0 else {
                throw DeviceError("macOS declined brightness control. Use software dimming in Display.")
            }
            revision += 1; issue = nil
        } catch { issue = error.localizedDescription }
    }
    func setDock(_ enabled:Bool) {
        do {
            guard let prior = ScreenService.dockGet?(), ScreenService.dockSet != nil else { throw DeviceError("Dock control is unavailable.") }
            if prior == (enabled ? 1:0) && saved.dock == nil { return }
            var next = saved
            if next.dock == nil || worker?.isRunning != true { next.dock = next.dock ?? prior; try protect(next) }
            ScreenService.dockSet?(enabled ? 1:0)
            revision += 1; issue = nil
        } catch { issue = error.localizedDescription }
    }
    func disable(_ item:ScreenService.Feature,_ disable:Bool) {
        do {
            let current = ScreenService.frames(item)
            guard !current.isEmpty else { throw DeviceError("This Mac does not expose this display control.") }
            var next = saved
            if disable {
                if next.flags[item] == nil { next.flags[item] = current; try protect(next) }
                let requested = current.mapValues { _ in false }
                let applied = ScreenService.frames(item,set:requested)
                if applied != requested {
                    guard ScreenService.frames(item,set:current) == current else {
                        throw DeviceError("A partial change could not be restored. Use Restore hardware again.")
                    }
                    next.flags[item] = nil
                    try protect(next)
                    throw DeviceError("macOS denied this framebuffer change. The previous setting was requested again.")
                }
            } else if let baseline = saved.flags[item] {
                guard ScreenService.frames(item,set:baseline) == baseline else { throw DeviceError("Could not verify restoration. Try Restore hardware.") }
                next.flags[item] = nil; try protect(next)
            }
            issue = nil
        } catch { issue = error.localizedDescription }
    }
    func changeMode(_ id:UInt32,_ rate:Int32) {
        guard trial == nil, let prior = CGDisplayCopyDisplayMode(id)?.ioDisplayModeID, prior != rate else { return }
        do {
            var next = saved
            firstTrial = next.rates[id] == nil
            if firstTrial { next.rates[id] = prior }; try protect(next)
            previousRate = prior
            guard ScreenService.mode(id,rate) else { throw DeviceError("The display refused that refresh rate.") }
            trial = id; issue = nil
            timer = Timer.scheduledTimer(withTimeInterval:12,repeats:false) { [weak self] _ in
                Task { @MainActor in self?.finishMode(false) }
            }
        } catch { issue = error.localizedDescription }
    }
    func finishMode(_ keep:Bool) {
        guard let id = trial else { return }
        timer?.invalidate()
        if !keep, let old = previousRate {
            if !ScreenService.mode(id,old) { issue = "Could not revert. Use Restore hardware." }
            else if firstTrial { var next = saved; next.rates[id] = nil; try? protect(next) }
        }
        trial = nil; revision += 1
    }
}

struct HardwareView:View {
    @ObservedObject var control:HardwareControl
    @State private var features = ScreenService.Feature.allCases.filter { !ScreenService.frames($0).isEmpty }
    var body: some View {
        Section("Hardware · temporary changes") {
            Text("Choose a display below. Controls are shown when the driver reports support. Changing display modes can briefly blank the screen.").font(.callout).foregroundStyle(.secondary)
            Button("Restore hardware and Dock") { control.restore() }
            if let issue = control.issue { Text(issue).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
            if control.trial != nil {
                Text("Keep the new rate? It reverts automatically in 12 seconds.").bold()
                HStack {
                    Button("Keep") { control.finishMode(true) }.buttonStyle(.borderedProminent)
                    Button("Revert now") { control.finishMode(false) }
                }
            }
        }
        ForEach(NSScreen.screens,id:\.self) { screen in
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                ScreenPanel(control:control,id:number.uint32Value,name:screen.localizedName)
            }
        }
        if !features.isEmpty {
            Section("Apple display pipeline · all screens") {
                ForEach(features,id:\.self) { feature in
                    if control.accessible[feature] == false {
                        LabeledContent(feature == .dither ? "Temporal dithering":"Uniformity correction",value:"Read only")
                    } else {
                    Toggle(feature == .dither ? "Disable temporal dithering":"Disable uniformity correction",isOn:Binding(get:{
                        control.saved.flags[feature] != nil
                    },set:{ control.disable(feature,$0) })).disabled(control.accessible[feature] != true)
                    }
                }
                Text("Read only means macOS denied control of the driver. Available changes can affect gradients or brightness uniformity.").font(.callout).foregroundStyle(.secondary).onAppear { control.checkDrivers() }
            }
        }
        Section("Displays") {
            Button("Open macOS Displays settings") { if let url = URL(string:"x-apple.systempreferences:com.apple.Displays-Settings.extension") { NSWorkspace.shared.open(url) } }
        }
    }
}
struct ScreenPanel:View {
    @ObservedObject var control:HardwareControl
    let id:UInt32
    let name:String
    @State private var level:Double?
    @State private var modes = [CGDisplayMode]()
    @State private var active:Int32?
    func load() {
        level = ScreenService.brightness(id).map(Double.init)
        modes = ScreenService.modes(id)
        active = CGDisplayCopyDisplayMode(id)?.ioDisplayModeID
    }
    func title(_ mode:CGDisplayMode) -> String {
        mode.refreshRate > 0 ? String(format:"%.2f Hz",mode.refreshRate) : "Variable / default"
    }
    var body: some View {
        Section(name) {
            if let value = level {
                HStack {
                    Text("Backlight")
                    Slider(value:Binding(get:{level ?? 0.5},set:{level = $0}),in:0.05...1,onEditingChanged:{ editing in
                        if !editing { control.setBrightness(id,level ?? value) }
                    })
                    Text("\(Int((value*100).rounded()))%").monospacedDigit()
                }
                HStack {
                    Button("− 5%") { control.setBrightness(id,value-0.05) }
                    Button("+ 5%") { control.setBrightness(id,value+0.05) }
                    Button("Full backlight") { control.setBrightness(id,1) }
                }
                Text("For a fixed backlight, choose a level here and adjust software dimming under Display. Automatic brightness on the Mac may still change it.").font(.callout).foregroundStyle(.secondary)
            } else { Text("Hardware brightness unavailable. Use Display → Dim.") }
            if let current = modes.first(where:{ $0.ioDisplayModeID == active }) {
                LabeledContent("Resolution",value:"\(current.width) × \(current.height)")
                if Set(modes.map(title)).count < 2 {
                    LabeledContent("Refresh rate",value:title(current) + " · fixed")
                } else {
                Menu("Refresh rate · " + title(current)) {
                    ForEach(modes,id:\.ioDisplayModeID) { mode in
                        Button(title(mode)) { control.changeMode(id,mode.ioDisplayModeID) }.disabled(mode.ioDisplayModeID == active)
                    }
                }.disabled(control.trial != nil || modes.count < 2)
                }
            }
            Button("Refresh values") { load() }.onAppear { load() }
        }.onChange(of:control.revision) { load() }.onChange(of:control.trial) { load() }
    }
}
