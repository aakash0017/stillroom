import SwiftUI

extension Color {
    init(hex: Int) { self.init(red:Double(hex>>16)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255) }
}
extension Look {
    var base: Color { Color(hex: [Look.linen:0xF5F1E7,.pine:0xE7EDE5,.graphite:0xEDEDED,.night:0x202622][self]!) }
    var ink: Color { Color(hex:self == .night ? 0xF5F1E7:0x242E29) }
    var accent: Color { Color(hex:[Look.linen:0x925029,.pine:0x28614A,.graphite:0x434343,.night:0xE4B788][self]!) }
}
struct Tint: View {
    var dim: Double
    var warmth: Double
    var body: some View {
        ZStack { Color.orange.opacity(warmth*0.20); Color.black.opacity(dim*0.48) }
            .allowsHitTesting(false).ignoresSafeArea()
    }
}
struct Root: View {
    @EnvironmentObject var d: Desk
    var body: some View {
        HStack(spacing:0) {
            if d.section != .home && !(d.prefs.hideSidebar && d.clock.running && d.section != .settings) { sidebar; Divider() }
            VStack(spacing:0) {
                if d.section != .home {
                HStack(spacing:16) {
                    Text(d.section.rawValue).font(.system(size:25,weight:.medium,design:.serif))
                    Spacer()
                    if d.clock.running {
                        Button { d.go(.focus) } label: { Label(d.clock.time,systemImage:"timer").monospacedDigit() }
                    }
                    Button { d.importFile() } label: { Image(systemName:"square.and.arrow.down") }.help("Open PDF or text file  ⌘O")
                    Button { d.newNote(); d.go(.notes) } label: { Image(systemName:"square.and.pencil") }.help("New note  ⌘N")
                    Button { d.quick.toggle() } label: { Image(systemName:"slider.horizontal.3") }
                        .help("Quick settings  ⌘K").popover(isPresented:$d.quick) { Quick() }
                }.buttonStyle(.plain).font(.system(size:16)).padding(.horizontal,26).frame(height:72)
                Divider()
                }
                LimitBanner()
                if d.store == nil { Text("Local storage unavailable. Changes will not persist.").foregroundStyle(.red).padding(6) }
                if d.breakLeft > 0 {
                    HStack { Text("Look into the distance for \(d.breakLeft) seconds."); Spacer(); Button("Dismiss") { d.breakLeft = 0 } }.padding(12).background(.orange.opacity(0.14))
                }
                content.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .frame(minWidth:900,minHeight:620)
        .ignoresSafeArea(.container,edges:d.section == .home ? .top : [])
        .background(d.theme.base.ignoresSafeArea()).foregroundStyle(d.theme.ink).tint(d.theme.accent)
        .preferredColorScheme(d.theme == .night ? .dark:.light)
        .saturation(1-d.prefs.gray).contrast(d.fullColor ? 1 : d.prefs.contrast)
        .overlay { if !d.filterOn && !d.fullColor { Tint(dim:d.prefs.dim,warmth:d.prefs.warmth) } }
        .onChange(of:d.library.prefs) { old,new in
            d.save()
            let changesColor = d.quiet ? old.displayLevels != new.displayLevels :
                (old.dim != new.dim || old.warmth != new.warmth || old.contrast != new.contrast)
            if changesColor && (d.filterOn || d.fullColor) { d.updateFilter() }
        }
        .onChange(of:d.library.prefs.islandEnabled) { if d.shelf != d.islandEnabled { d.shelf = d.islandEnabled; d.updateShelf() } }
        .onChange(of:d.library.prefs.shelfCount) { d.island.reload() }
        .onChange(of:d.library.prefs.runningApps) { d.island.reload() }
        .onChange(of:d.library.prefs.pins) { d.island.reload() }
        .onChange(of:d.library.prefs.hidden) { d.island.reload() }
        .onChange(of:d.theme) { if d.wallpaper || d.quiet { d.updateWallpaper() } }
        .onChange(of:d.prefs.searchShortcut) { d.registerSearch() }
        .onChange(of:d.prefs.nativeWallpaper) { d.syncDesktopImages() }
        .onChange(of:d.prefs.islandHover) { if !d.prefs.hoverToOpen { d.island.dismiss() } }
        .onChange(of:d.wallpaperScene) { if d.quiet || d.wallpaper { d.updateWallpaper() } }
        .alert("Stillroom",isPresented:Binding(get:{ d.message != nil },set:{ if !$0 { d.message = nil } })) {
            Button("OK") { d.message = nil }
        } message: { Text(d.message ?? "") }
    }
    var sidebar: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack { Image(systemName:"leaf.fill"); if d.prefs.labels { Text("Stillroom").font(.system(size:22,weight:.semibold,design:.serif)) } }
                .foregroundStyle(d.theme.accent).padding(.leading,12).padding(.top,42).padding(.bottom,20)
            ForEach(SectionID.allCases) { dest in
                if dest == .settings { Spacer() }
                Button { d.go(dest) } label: {
                    HStack(spacing:12) {
                        Image(systemName:dest.icon).frame(width:20)
                        if d.prefs.labels { Text(dest.rawValue); Spacer() }
                    }.font(.system(size:14,weight:d.section == dest ? .semibold:.regular))
                    .padding(.horizontal,12).frame(height:d.prefs.compact ? 32:41)
                    .background(d.section == dest ? d.theme.accent.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:9))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).help(dest.rawValue)
            }
            if d.prefs.labels { Label("On this Mac",systemImage:"lock").font(.caption).opacity(0.65).padding(12) }
        }.padding(.horizontal,12).padding(.bottom,14).frame(width:d.prefs.labels ? 182:72)
        .background(d.theme.ink.opacity(0.035).ignoresSafeArea())
    }
    @ViewBuilder var content: some View {
        switch d.section {
        case .home: Home().onExitCommand { if d.quiet && !d.search.isOpen && !d.quick { d.restoreDesktop() } }
        case .apps: Launcher()
        case .library: Reader()
        case .notes: Notes()
        case .sketches: Drawings()
        case .focus: Focus()
        case .music: AudioPane()
        case .settings: PreferencesView()
        }
    }
}
struct Row: View {
    let icon:String, title:String, detail:String
    var body: some View {
        HStack(spacing:12) {
            Image(systemName:icon).font(.title3).frame(width:26)
            VStack(alignment:.leading,spacing:4) { Text(title).lineLimit(1); Text(detail).font(.caption).foregroundStyle(.secondary) }
            Spacer(); Image(systemName:"chevron.right").opacity(0.5)
        }.contentShape(Rectangle())
    }
}
struct Launcher: View {
    @EnvironmentObject var d: Desk
    var pinned = false
    @State var query = ""
    var matches: [LocalApp] {
        d.apps.filter { !d.prefs.hidden.contains($0.id) && (!pinned || d.prefs.pins.contains($0.id)) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
    }
    var body: some View {
        if pinned { grid }
        else {
            VStack {
                HStack { TextField("Find an application",text:$query).textFieldStyle(.roundedBorder)
                    Button("Refresh") { d.apps = LocalApp.scan() } }
                ScrollView { grid }
                Text("Right-click an app to pin or hide it.").font(.caption).foregroundStyle(.secondary)
            }.padding(22)
        }
    }
    var grid: some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:106))],spacing:16) {
            ForEach(matches) { item in
                Button { d.launch(item) } label: {
                    VStack(spacing:7) {
                        if d.prefs.showIcons { Image(nsImage:NSWorkspace.shared.icon(forFile:item.id)).resizable().frame(width:42,height:42) }
                        Text(item.name).lineLimit(1)
                    }.padding(6).frame(maxWidth:.infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).contextMenu {
                    Button(d.prefs.pins.contains(item.id) ? "Unpin":"Pin to Home and Island") {
                        d.library.prefs.togglePin(item.id)
                    }
                    Button("Hide") { d.library.prefs.hidden.append(item.id); d.library.prefs.pins.removeAll { $0 == item.id } }
                }
            }
        }.padding(.vertical,10)
    }
}
struct Focus: View {
    @EnvironmentObject var d: Desk
    var body: some View {
        ScrollView {
            VStack(spacing:24) {
                Picker("Duration",selection:$d.library.minutes) {
                    ForEach([5,15,25,45,60,90],id:\.self) { Text("\($0) min").tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:440).disabled(d.clock.running)
                    .onChange(of:d.library.minutes) { _,n in d.clock.reset(n); d.save() }
                ZStack {
                    Circle().stroke(d.theme.ink.opacity(0.09),lineWidth:9)
                    Circle().trim(from:0,to:Double(d.clock.remaining)/Double(d.clock.duration))
                        .stroke(d.theme.accent,style:StrokeStyle(lineWidth:9,lineCap:.round)).rotationEffect(.degrees(-90))
                    Text(d.clock.time).font(.system(size:56,design:.rounded)).monospacedDigit()
                }.frame(width:240,height:240)
                HStack {
                    Button(d.clock.running ? "Pause" : (d.clock.remaining == d.clock.duration ? "Start session":"Resume")) { d.clock.toggle(Date()) }.buttonStyle(.borderedProminent)
                    Button("Reset") { d.clock.reset(d.library.minutes) }
                }.controlSize(.large)
                Button("Focus and break settings") { d.panel = "Focus"; d.go(.settings) }.buttonStyle(.link)
                if d.prefs.track && Calendar.current.isDateInToday(d.library.usageDay) {
                    Divider()
                    Text("Today in Stillroom").font(.headline)
                    ForEach(d.library.usage.keys.sorted(),id:\.self) { key in
                        let s = d.library.usage[key] ?? 0
                        HStack { Text(key); Spacer(); Text("\(s/60)m \(s%60)s").monospacedDigit() }
                    }
                }
            }.frame(maxWidth:520).frame(maxWidth:.infinity).padding(32)
        }
    }
}
struct AudioPane: View {
    @EnvironmentObject var d: Desk
    var body: some View {
        VStack(spacing:24) {
            Image(systemName:"waveform").font(.system(size:64)).foregroundStyle(d.theme.accent)
            Text(d.audio == nil ? "Play a local audio file" : d.track).font(.title2)
            if let player = d.audio {
                Slider(value:Binding(get:{player.currentTime},set:{player.currentTime = $0}), in:0...max(player.duration,1))
                HStack {
                    Button(player.isPlaying ? "Pause":"Play") {
                        if player.isPlaying { player.pause() } else { if player.currentTime >= player.duration { player.currentTime = 0 }; player.play() }
                        d.objectWillChange.send()
                    }
                    Button("Stop") { player.stop(); player.currentTime = 0; d.objectWillChange.send() }
                    Toggle("Repeat",isOn:Binding(get:{player.numberOfLoops != 0},set:{player.numberOfLoops = $0 ? -1:0}))
                }
                Slider(value:Binding(get:{Double(player.volume)},set:{player.volume = Float($0)}),in:0...1) { Text("Volume") }
            }
            Button("Choose audio…") { d.loadTrack() }
        }.frame(maxWidth:420).padding()
    }
}

struct Notes: View {
    @EnvironmentObject var d: Desk
    @State var search = ""
    @State var deleting = false
    var compact = false
    var body: some View {
        HStack(spacing:0) {
            if !compact {
                VStack(spacing:14) {
                    TextField("Search notes",text:$search).textFieldStyle(.roundedBorder)
                    ScrollView {
                        ForEach(d.library.notes.filter { search.isEmpty || $0.text.localizedCaseInsensitiveContains(search) }) { note in
                            Button { d.noteID = note.id } label: {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(note.title).lineLimit(2)
                                    Text(note.updated.formatted(date:.abbreviated,time:.omitted)).font(.caption).opacity(0.65)
                                }.frame(maxWidth:.infinity,alignment:.leading).padding(10).background(note.id == d.noteID ? d.theme.accent.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:9))
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(14).frame(width:196)
                Divider()
            }
            VStack {
                HStack {
                    Button { d.newNote(); search = "" } label: { Label("New",systemImage:"plus") }
                    if let i = d.noteIndex {
                        Spacer()
                        Text("\(d.library.notes[i].text.split(whereSeparator:\.isWhitespace).count) words").font(.caption)
                        if !compact {
                            Button("Delete",role:.destructive) { deleting = true }
                                .confirmationDialog("Delete this note?",isPresented:$deleting) {
                                    Button("Delete note",role:.destructive) { d.library.notes.remove(at:i); d.noteID = d.library.notes.first?.id; d.save() }
                                }
                        }
                    }
                }
                if let i = d.noteIndex {
                    TextEditor(text:Binding(get:{ d.library.notes.first(where:{$0.id == d.noteID})?.text ?? "" },set:{ newValue in
                        guard let index = d.noteIndex else { return }
                        d.library.notes[index].text = newValue; d.library.notes[index].updated = Date(); d.save()
                    })).id(d.library.notes[i].id)
                    .scrollContentBackground(.hidden)
                    .font(.system(size:d.prefs.typeSize,design:d.prefs.face == "Serif" ? .serif : d.prefs.face == "Mono" ? .monospaced:.default))
                    .lineSpacing(d.prefs.spacing).padding(.vertical,12)
                    .autocorrectionDisabled()
                } else {
                    Spacer(); Button("Start a note") { d.newNote() }.buttonStyle(.borderedProminent); Spacer()
                }
            }.padding(18).frame(maxWidth:.infinity)
        }
    }
}

struct Wallpaper: View {
    let scene:String, look:Look
    var body: some View {
        ZStack {
            look.base
            if let entry = DailyGallery.shared.entry(named:scene), let image = DailyGallery.shared.image(for:entry) {
                StillBackground(image:image)
            } else if scene != "Plain" { Landscape(scene:scene,look:look) }
        }.ignoresSafeArea()
    }
}
