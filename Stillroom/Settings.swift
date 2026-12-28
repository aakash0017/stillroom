import SwiftUI

struct Adjustment: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    init(_ title:String,_ v:Binding<Double>,_ range:ClosedRange<Double> = 0...1) {
        self.title = title; _value = v; self.range = range
    }
    var body: some View {
        LabeledContent(title) {
            HStack(spacing:12) {
                Slider(value:$value,in:range).accessibilityLabel(title)
                Text("\(Int((value*100).rounded()))%").monospacedDigit().frame(width:44,alignment:.trailing)
            }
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
    @State private var advanced = false
    var body: some View {
        HStack(spacing:0) {
            ScrollView {
                VStack(spacing:4) {
                    ForEach(SettingsPage.allCases,id:\.self) { page in
                        NavigationRow(title:page.rawValue,selected:d.panel == page) { d.panel = page }
                    }
                }.padding(12)
            }.frame(width:156)
            Divider()
            Form {
                switch d.panel {
                case .theme: theme
                case .keyboard: keys
                case .about: about; privacy
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden).id(d.panel)
        }
    }

    @ViewBuilder var theme:some View {
        Section {
            VStack(spacing:12) {
                ThemePreview().frame(height:178)
                ThemeChoices()
            }.padding(.vertical,3)
        }

        Section {
            Adjustment("Brightness",d.level(\.brightness),DisplayLevels.brightnessRange)
            Adjustment("Warmth",d.level(\.warmth))
            Adjustment("Contrast",d.level(\.contrast),0.75...1.45)
            Toggle("Grayscale across apps",isOn:Binding(get:{d.prefs.grayscaleOnStart != false},
                                                            set:{d.settings.prefs.grayscaleOnStart = $0}))
            HStack {
                Text(d.quiet ? "\(d.theme.rawValue) tint applies across apps." : "Start Stillroom to apply the \(d.theme.rawValue) tint across apps.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button("Reset \(d.theme.rawValue)") {
                    let look = d.theme
                    d.settings.prefs[levelsFor:look] = look.defaultLevels
                }.help("Restore this theme’s brightness, warmth and contrast")
            }
            if let issue = d.colorIssue { Text(issue).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
        }

        Section("Wallpaper") {
            WallpaperSettings()
            Toggle("Match the Mac wallpaper",isOn:Binding(get:{d.prefs.nativeWallpaper != false},set:{d.settings.prefs.nativeWallpaper = $0}))
            if let issue = d.wallpaperIssue { Text(issue).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
        }

        Section("Schedule") {
            Toggle("Switch themes by time of day",isOn:$d.settings.prefs.auto)
            if d.prefs.auto {
                LookPicker(title:"Day",choice:$d.settings.prefs.dayLook)
                Stepper("Day begins at \(d.prefs.morning):00",value:$d.settings.prefs.morning,in:0...23)
                LookPicker(title:"Night",choice:$d.settings.prefs.nightLook)
                Stepper("Night begins at \(d.prefs.evening):00",value:$d.settings.prefs.evening,in:0...23)
                if d.prefs.morning == d.prefs.evening { Text("Matching hours keep the day theme active.") }
            }
        }
        Section("Stillroom") {
            Toggle("Start when Stillroom opens",isOn:Binding(get:{d.prefs.startOnOpen == true},set:{d.settings.prefs.startOnOpen = $0}))
            Toggle("Auto-hide the Mac Dock",isOn:Binding(get:{d.prefs.hideDockOnStart != false},set:{d.settings.prefs.hideDockOnStart = $0}))
            if let issue = d.dockIssue { Text(issue).font(.callout).foregroundStyle(.secondary) }
            DisclosureGroup("Note text") {
                Picker("Typeface",selection:$d.settings.prefs.face) {
                    ForEach(["Serif","Sans","Mono"],id:\.self) { Text($0) }
                }
                Stepper("Text size  \(Int(d.prefs.typeSize)) pt",value:$d.settings.prefs.typeSize,in:12...36)
                Stepper("Line spacing  \(Int(d.prefs.spacing)) pt",value:$d.settings.prefs.spacing,in:0...14)
            }
            DisclosureGroup("Display hardware",isExpanded:$advanced) {
                if advanced { HardwareView(control:d.hardware) }
            }
        }
    }

    var keys: some View {
        Group {
            Section("Stillroom Search") {
                Toggle("Use ⌘Space from any app",isOn:Binding(get:{d.prefs.searchShortcut != false},set:{
                    d.settings.prefs.searchShortcut = $0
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
            LabeledContent("Apps and tools",value:"⌘J")
            LabeledContent("Start or restore Stillroom",value:"⇧⌘D")
            LabeledContent("New note",value:"⌘N")
            LabeledContent("Settings",value:"⌘,")
            LabeledContent("Restore Mac appearance",value:"⇧⌘0")
        }
    }
    var privacy: some View {
        Group {
            Section("Offline by design") {
                LabeledContent("Network access",value:"Disabled")
                LabeledContent("Analytics and automatic updates",value:"None")
                LabeledContent("Mac preferences",value:"Display colors and Dock")
                Text("Start requests the selected changes. Restore returns the previous colors, Dock behavior and wallpaper.").font(.callout).foregroundStyle(.secondary)
                Text("Apps you launch use their own network settings.").foregroundStyle(.secondary)
            }
            Section("Local storage") {
                Text("Stillroom saves notes, preferences and pinned apps locally.").foregroundStyle(.secondary)
                if let store = d.store {
                    Text(store.root.path).textSelection(.enabled).font(.caption)
                    Button("Show folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.root]) }
                }
            }
        }
    }
    var about: some View {
        Section("Stillroom 0.7.6") {
            Text("A quieter Mac desktop with daily wallpapers, app shortcuts and display controls.")
            Button("Reset preferences…") { resetting = true }.confirmationDialog("Reset preferences and clear pinned apps? Your notes will stay in place.",isPresented:$resetting,titleVisibility:.visible) {
                Button("Reset preferences") {
                    d.restoreDesktop(); d.settings.prefs = Preferences()
                    d.save()
                }
            }
        }
    }
}

private struct ThemeChoices:View {
    @EnvironmentObject var d:Desk
    var body:some View {
        HStack(spacing:8) {
            ForEach(Look.allCases,id:\.self) { look in
                let selected = d.theme == look
                Button {
                    d.settings.prefs.chooseTheme(look,at:d.now)
                } label: {
                    HStack(spacing:7) {
                        Circle().fill(look.accent).frame(width:15,height:15)
                            .overlay {
                                if selected {
                                    Image(systemName:"checkmark").font(.system(size:9,weight:.bold)).foregroundStyle(look.base)
                                }
                            }
                        Text(look.rawValue).fontWeight(selected ? .semibold : .medium).lineLimit(1)
                    }.foregroundStyle(look.ink).frame(maxWidth:.infinity).frame(height:36)
                        .background(look.base,in:RoundedRectangle(cornerRadius:9))
                        .overlay { RoundedRectangle(cornerRadius:9).strokeBorder(selected ? d.theme.accent : d.theme.ink.opacity(0.16),lineWidth:selected ? 1.5:1) }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
            }
        }
    }
}

struct ThemePreview: View {
    @EnvironmentObject var d:Desk
    var body:some View {
        let look = d.theme
        let profile = d.displayProfile
        let gains = profile.gains
        let item = d.today
        let shape = RoundedRectangle(cornerRadius:12,style:.continuous)
        ZStack(alignment:.leading) {
            if let item,let image = DailyGallery.shared.image(for:item) {
                LivingWallpaper(item:item,image:image,look:look,animate:false,arrival:1)
                    .saturation(look == .graphite ? 0:1)
            } else {
                Landscape(scene:d.prefs.scene,look:look,arrival:1)
            }
            LinearGradient(stops:[
                .init(color:look.base.opacity(0.87),location:0),
                .init(color:look.base.opacity(0.67),location:0.27),
                .init(color:look.base.opacity(0),location:0.60)
            ],startPoint:.leading,endPoint:.trailing)
            VStack(alignment:.leading,spacing:2) {
                Text(d.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.system(size:12,weight:.medium))
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(d.prefs.homeTime(at:d.now))
                        .font(.system(size:49,design:.serif)).tracking(-1.5)
                    if !d.prefs.military {
                        Text(Calendar.current.component(.hour,from:d.now) < 12 ? "AM" : "PM")
                            .font(.caption.weight(.semibold))
                    }
                }
                if let item, d.prefs.dailyFacts != false {
                    Text(item.title).font(.system(size:15,weight:.medium,design:.serif)).lineLimit(1)
                        .padding(.top,5)
                }
            }.padding(.leading,26).foregroundStyle(look.ink)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
        .compositingGroup()
        // During a session macOS already applies these changes to this window.
        .saturation(!d.quiet && profile.grayscale ? 0:1)
        .contrast(d.quiet ? 1:profile.levels.contrast)
        .colorMultiply(d.quiet ? .white : Color(red:gains.x,green:gains.y,blue:gains.z))
        .clipShape(shape)
        .overlay { shape.strokeBorder(look.ink.opacity(0.12),lineWidth:1) }
        .accessibilityElement(children:.ignore).accessibilityLabel("Desktop preview, " + look.rawValue)
    }
}
