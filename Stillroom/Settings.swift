import SwiftUI

struct Quick: View {
    @EnvironmentObject var d: Desk
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Text("Quick settings").font(.title3.bold())
            Button(d.quiet ? "Restore Mac appearance":"Start Stillroom") { d.quick = false; d.toggleQuiet() }
            LookPicker(title:"Theme",choice:$d.library.prefs.look).disabled(d.prefs.auto)
            Adjustment("Dim",d.quiet ? d.level(\.dim) : $d.library.prefs.dim)
            Adjustment("Warmth",d.quiet ? d.level(\.warmth) : $d.library.prefs.warmth)
            Toggle("Extend tint to screen",isOn:$d.filterOn).disabled(d.fullColor).onChange(of:d.filterOn) { d.updateFilter() }
            Button("All settings") { d.quick = false; d.section = .settings }
        }.frame(width:285).padding(20)
    }
}
struct Adjustment: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    init(_ title:String,_ v:Binding<Double>,_ range:ClosedRange<Double> = 0...1) {
        self.title = title; _value = v; self.range = range
    }
    var body: some View {
        HStack {
            Text(title).frame(minWidth:64,alignment:.leading)
            Slider(value:$value,in:range)
            Text("\(Int((value*100).rounded()))%").monospacedDigit().frame(width:44)
        }
    }
}
struct LookPicker: View {
    let title:String
    @Binding var choice: Look
    var body: some View {
        Picker(title,selection:$choice) {
            ForEach(Look.allCases,id:\.self) { Text($0.rawValue).tag($0) }
        }
    }
}
struct PreferencesView: View {
    @EnvironmentObject var d: Desk
    @State var resetting = false
    @AppStorage("showLeaf") var showLeaf = true
    let panels = ["Mac Desktop","Workspace","Hardware","Display","Appearance","Home","Bars","Reading","Writing","Focus","App Limits","Usage","Keyboard","Privacy","About"]
    var body: some View {
        HStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:4) {
                    ForEach(panels,id:\.self) { name in
                        Button { d.panel = name } label: {
                            Text(name).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.vertical,9)
                                .background(d.panel == name ? d.theme.accent.opacity(0.14):.clear,in:RoundedRectangle(cornerRadius:8))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(14)
            }.frame(width:154)
            Divider()
            Form {
                switch d.panel {
                case "Mac Desktop": desktop
                case "Workspace": WorkspacePanel()
                case "Hardware": HardwareView(control:d.hardware)
                case "Display": display
                case "Appearance": appearance
                case "Home": home
                case "Bars": bars
                case "Reading": reading
                case "Writing": writing
                case "Focus": focus
                case "App Limits": AppLimitsView()
                case "Usage": usage
                case "Keyboard": keys
                case "Privacy": privacy
                default: about
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden).id(d.panel)
        }
    }
    var desktop: some View {
        Group {
            Section("Stillroom") {
                Button(d.quiet ? "Restore Mac appearance" : "Start Stillroom") { d.toggleQuiet() }
                    .buttonStyle(.borderedProminent)
                Text("Start applies these settings across your Mac. Press ⇧⌘0 to restore your desktop and colors.").font(.callout).foregroundStyle(.secondary)
                Toggle("Start when Stillroom opens",isOn:Binding(get:{d.prefs.startOnOpen == true},set:{d.library.prefs.startOnOpen = $0}))
            }
            Section("During a session") {
                Toggle("Grayscale across apps",isOn:Binding(get:{d.prefs.grayscaleOnStart != false},set:{
                    d.library.prefs.grayscaleOnStart = $0
                    if d.quiet { d.mono = $0; d.updateFilter() }
                }))
                Toggle("Auto-hide the Dock during Stillroom",isOn:Binding(get:{d.prefs.hideDockOnStart != false},set:{
                    d.library.prefs.hideDockOnStart = $0
                    if d.quiet { d.applyDock() }
                }))
                if let issue = d.dockIssue { Text(issue).font(.callout).foregroundStyle(.secondary) }
                Toggle("Match the Mac wallpaper",isOn:Binding(get:{d.prefs.nativeWallpaper != false},set:{d.library.prefs.nativeWallpaper = $0}))
                Adjustment("Dim",d.level(\.dim))
                Adjustment("Warmth",d.level(\.warmth))
                Adjustment("Contrast",d.level(\.contrast),0.75...1.45)
                Button("Reset display levels") { d.library.prefs.displayLevels = DisplayLevels() }
                if let issue = d.wallpaperIssue { Text(issue).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
                if let issue = d.colorIssue { Text(issue).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
            }
            Section("Desktop") {
                Toggle("Dynamic Island",isOn:$d.islandEnabled)
                Button("Customize Dynamic Island") { d.panel = "Bars" }
                Toggle("Show landscape behind desktop icons",isOn:$d.wallpaper).disabled(d.quiet).onChange(of:d.wallpaper) { d.updateWallpaper() }
                WallpaperSettings()
                Button("Enter or leave full screen") { NSApp.mainWindow?.toggleFullScreen(nil) }.disabled(d.quiet)
                Text("Stillroom restores the previous wallpaper when you end a session. Full screen uses its own macOS Space.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    var display: some View {
        Group {
            Section("Display") {
                Adjustment("Dim",d.quiet ? d.level(\.dim) : $d.library.prefs.dim)
                Adjustment("Warmth",d.quiet ? d.level(\.warmth) : $d.library.prefs.warmth)
                Adjustment("Grayscale in Stillroom",$d.library.prefs.gray)
                Adjustment("Contrast",d.quiet ? d.level(\.contrast) : $d.library.prefs.contrast,0.75...1.45)
                Button("Restore neutral display") {
                    d.restoreDesktop(); d.library.prefs.dim = 0; d.library.prefs.warmth = 0
                    d.library.prefs.gray = 0; d.library.prefs.contrast = 1
                }
            }
            if !d.quiet {
                Section("Manual adjustments across apps") {
                    Toggle("Apply display colors system-wide",isOn:$d.fullColor).onChange(of:d.fullColor) {
                        if d.fullColor { d.filterOn = false }; d.updateFilter()
                    }
                    Toggle("Black and white on all displays",isOn:$d.mono).onChange(of:d.mono) { d.updateFilter() }
                    Text("Start applies your saved levels to all screens. These manual adjustments apply until you restore or start a session.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("Optional screen tint") {
                Toggle("Extend dimming and warmth outside Stillroom",isOn:$d.filterOn).disabled(d.fullColor).onChange(of:d.filterOn) { d.updateFilter() }
                Picker("Screen",selection:$d.displayID) {
                    Text("All displays").tag(nil as Int?)
                    ForEach(Array(NSScreen.screens.enumerated()),id:\.offset) { n,s in Text(s.localizedName).tag(n as Int?) }
                }.onChange(of:d.displayID) { d.updateFilter() }
                Text("A click-through overlay adds color and shade to regular windows. Use Mac Desktop for system-wide color controls. The overlay starts off and closes with the window.").font(.callout).foregroundStyle(.secondary)
                Text("To clear the overlay, use the leaf menu or press ⇧⌘0 in Stillroom.").font(.callout)
            }
        }
    }
    var appearance: some View {
        Group {
            Section("Theme") {
                LookPicker(title:"Theme",choice:$d.library.prefs.look).disabled(d.prefs.auto)
                WallpaperSettings()
            }
            Section("Schedule") {
                Toggle("Switch theme by local time",isOn:$d.library.prefs.auto)
                if d.prefs.auto {
                    LookPicker(title:"Day",choice:$d.library.prefs.dayLook)
                    Stepper("Day begins at \(d.prefs.morning):00",value:$d.library.prefs.morning,in:0...23)
                    LookPicker(title:"Night",choice:$d.library.prefs.nightLook)
                    Stepper("Night begins at \(d.prefs.evening):00",value:$d.library.prefs.evening,in:0...23)
                    if d.prefs.morning == d.prefs.evening { Text("Matching hours keep the day theme active.") }
                }
            }
        }
    }
    var home: some View {
        Group {
            Section("Start here") {
                Picker("Opening view",selection:$d.library.prefs.start) {
                    ForEach(SectionID.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Show clock",isOn:$d.library.prefs.showTime)
                Toggle("Use 24-hour time",isOn:$d.library.prefs.military)
                Text("Press ⌘J to find apps and tools from any view. Pinned apps come first.").foregroundStyle(.secondary)
            }
            Section("Apps") {
                Toggle("Show app icons",isOn:$d.library.prefs.showIcons)
                Button("Show all hidden apps (\(d.prefs.hidden.count))") { d.library.prefs.hidden = [] }.disabled(d.prefs.hidden.isEmpty)
                Button("Clear pinned apps") { d.library.prefs.pins = [] }.disabled(d.prefs.pins.isEmpty)
                Text("Press ⌘J and use the pin beside an app to add it to Home and the island. Right-click any app in Apps to hide it.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    @ViewBuilder var bars: some View {
        Section("Dynamic Island") {
            Toggle("Show above other apps",isOn:$d.islandEnabled)
            Toggle("Expand on hover",isOn:Binding(get:{d.prefs.hoverToOpen},set:{d.library.prefs.islandHover = $0}))
            Toggle("Include running applications",isOn:Binding(get:{d.prefs.runningApps ?? true},set:{d.library.prefs.runningApps = $0}))
            Stepper("Up to \(d.prefs.shelfCount ?? 5) shortcuts",value:Binding(get:{d.prefs.shelfCount ?? 5},set:{d.library.prefs.shelfCount = $0}),in:1...12)
            Text("Click to open. Select a shortcut or move away to collapse. Press ⌥⌘J to keep it open or release it. The power button restores the desktop.").foregroundStyle(.secondary)
        }
        Section("Navigation") {
            Toggle("Show leaf in the Mac menu bar",isOn:$showLeaf)
            Toggle("Show sidebar labels",isOn:$d.library.prefs.labels)
            Toggle("Compact sidebar",isOn:$d.library.prefs.compact)
            Toggle("Hide sidebar during focus sessions",isOn:$d.library.prefs.hideSidebar)
        }
    }
    var reading: some View {
        Section("PDF reader") {
            Toggle("Resume at last page",isOn:$d.library.prefs.resume)
            Toggle("Show two pages when side notes are closed",isOn:$d.library.prefs.spread)
            Toggle("Warm paper background",isOn:$d.library.prefs.tinted)
            Text("Bookmarks and pen strokes stay with the local copy. PDF links are inactive. The original PDF is unchanged.").foregroundStyle(.secondary)
        }
    }
    var writing: some View {
        Group {
            Section("Notes") {
                Picker("Typeface",selection:$d.library.prefs.face) { ForEach(["Serif","Sans","Mono"],id:\.self) { Text($0) } }
                Stepper("Text size  \(Int(d.prefs.typeSize)) pt",value:$d.library.prefs.typeSize,in:12...36)
                Stepper("Line spacing  \(Int(d.prefs.spacing)) pt",value:$d.library.prefs.spacing,in:0...14)
                Text("The light fell across the page.").font(.system(size:d.prefs.typeSize,design:d.prefs.face == "Serif" ? .serif:d.prefs.face == "Mono" ? .monospaced:.default))
            }
            Section("Sketchbook") {
                Picker("Paper",selection:$d.library.prefs.rule) { ForEach(["Dots","Lines","Blank"],id:\.self) { Text($0) } }
                Stepper("Pen width  \(Int(d.prefs.penSize))",value:$d.library.prefs.penSize,in:1...10)
            }
        }
    }
    var focus: some View {
        Group {
            Section("Focus timer") {
                Picker("Session length",selection:$d.library.minutes) { ForEach([5,15,25,45,60,90],id:\.self) { Text("\($0) minutes").tag($0) } }
                    .disabled(d.clock.running).onChange(of:d.library.minutes) { _,n in d.clock.reset(n); d.save() }
                Toggle("Play a sound at the end",isOn:$d.library.prefs.chime)
                Toggle("Hide sidebar during focus sessions",isOn:$d.library.prefs.hideSidebar)
            }
            Section("Eye breaks") {
                Toggle("Show in-app reminders",isOn:$d.library.prefs.breaks)
                Stepper("Every \(d.prefs.breakEvery) minutes",value:$d.library.prefs.breakEvery,in:1...90)
                Stepper("Rest for \(d.prefs.breakLength) seconds",value:$d.library.prefs.breakLength,in:5...90,step:5)
                Button("Take a break now") { d.breakLeft = d.prefs.breakLength }
            }
        }
    }
    var usage: some View {
        Section("Local usage") {
            Toggle("Count time in each Stillroom view today",isOn:$d.library.prefs.track)
            Text("Off by default. Counts only while Stillroom is active. App Limits separately counts selected apps when enabled. No document titles or keystrokes are saved. View totals in Focus.").foregroundStyle(.secondary)
            Button("Clear totals") { d.library.usage = [:]; d.save() }.disabled(d.library.usage.isEmpty)
        }
    }
    var keys: some View {
        Group {
            Section("Stillroom Search") {
                Toggle("Use ⌘Space from any app",isOn:Binding(get:{d.prefs.searchShortcut != false},set:{
                    d.library.prefs.searchShortcut = $0
                }))
                if d.searchShortcutActive {
                    Text("⌘Space is registered while this window is open. Turn it off here to release the shortcut.").foregroundStyle(.secondary)
                } else if d.prefs.searchShortcut != false {
                    Text("Another shortcut uses ⌘Space. Stillroom leaves it free to avoid opening two searches. Use ⌘J here, or turn off Show Spotlight search in Keyboard Shortcuts → Spotlight.").foregroundStyle(.secondary)
                    HStack {
                        Button("Open Keyboard Settings") {
                            if let url = URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        Button("Retry ⌘Space") { d.registerSearch() }
                    }
                }
            }
            keyboardList
        }
    }
    var keyboardList: some View {
        Section("Keyboard shortcuts") {
            ForEach(Array(SectionID.allCases.enumerated()),id:\.offset) { i,dest in LabeledContent(dest.rawValue,value:"⌘\(i+1)") }
            LabeledContent("New note",value:"⌘N")
            LabeledContent("Open file",value:"⌘O")
            LabeledContent("Pin or collapse Dynamic Island",value:"⌥⌘J")
            LabeledContent("Apps and tools",value:"⌘J")
            LabeledContent("Start or restore Stillroom",value:"⇧⌘D")
            LabeledContent("Quick settings",value:"⌘K")
            LabeledContent("Settings",value:"⌘,")
            LabeledContent("Start or pause focus",value:"⇧⌘F")
            LabeledContent("Clear screen tint",value:"⇧⌘0")
        }
    }
    var privacy: some View {
        Group {
            Section("Offline by design") {
                LabeledContent("Network access",value:"Disabled")
                LabeledContent("Analytics and automatic updates",value:"None")
                LabeledContent("Mac preferences",value:"Display colors and Dock")
                Text("Start requests the selected changes. Restore returns the previous colors, Dock behavior and wallpaper.").font(.callout).foregroundStyle(.secondary)
                LabeledContent("User-selected files",value:"Read only")
                Text("Other applications opened through the launcher run independently. Choose files stored on your Mac, outside synced folders.").foregroundStyle(.secondary)
            }
            Section("Local library") {
                LabeledContent("PDFs",value:String(d.library.books.count))
                LabeledContent("Notes",value:String(d.library.notes.count))
                LabeledContent("Drawings",value:String(d.library.sketches.count))
                if let store = d.store {
                    Text(store.root.path).textSelection(.enabled).font(.caption)
                    Button("Show folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.root]) }
                }
            }
        }
    }
    var about: some View {
        Section("Stillroom 0.7.1") {
            Text("A local reading and writing desk for macOS. Built with SwiftUI, AppKit and Core Graphics.")
            Button("Reset preferences…") { resetting = true }.confirmationDialog("Reset all preferences and pins? Your documents will stay.",isPresented:$resetting,titleVisibility:.visible) {
                Button("Reset preferences") {
                    d.restoreDesktop(); d.configureKeys(false); showLeaf = true; d.library.prefs = Preferences(); d.library.minutes = 25; d.clock.reset(25)
                    d.save()
                }
            }
        }
    }
}
