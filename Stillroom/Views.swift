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
    let profile:DisplayProfile
    var body: some View {
        let gains = profile.gains
        let floor = min(gains.x,gains.y,gains.z)
        let opacity = max(0.0001,1-floor)
        Color(red:(gains.x-floor)/opacity,green:(gains.y-floor)/opacity,blue:(gains.z-floor)/opacity)
            .opacity(1-floor).allowsHitTesting(false).ignoresSafeArea()
    }
}
struct PaneHeading: View {
    let title:String
    var brand = false
    @EnvironmentObject var d:Desk
    var body: some View {
        HStack(spacing:9) {
            if brand { Image(systemName:"leaf.fill").font(.system(size:15)).frame(width:20) }
            Text(title).font(.system(size:22,weight:.semibold,design:.serif)).lineLimit(1)
            Spacer(minLength:0)
            if !brand && d.section == .settings && d.panel == .theme {
                Button(d.quiet ? "Restore Mac appearance":"Start Stillroom") { d.toggleQuiet() }
                    .buttonStyle(.borderedProminent).padding(.trailing,24)
            }
        }
        .foregroundStyle(brand ? d.theme.accent : d.theme.ink)
        .padding(.leading,24).frame(height:72)
        Divider()
    }
}

struct NavigationRow: View {
    @EnvironmentObject var d:Desk
    let title:String
    var icon:String? = nil
    let selected:Bool
    let action:()->Void
    var body:some View {
        Button(action:action) {
            HStack(spacing:10) {
                if let icon { Image(systemName:icon).frame(width:20) }
                Text(title).lineLimit(1)
            }
            .font(.system(size:14,weight:selected ? .semibold:.regular))
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,12).frame(height:38)
            .background(selected ? d.theme.accent.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title)
            .accessibilityAddTraits(selected ? .isSelected:[])
    }
}

struct Root: View {
    @EnvironmentObject var d: Desk
    var body: some View {
        HStack(spacing:0) {
            if d.section != .home { sidebar; Divider() }
            VStack(spacing:0) {
                if d.section != .home { PaneHeading(title:d.section.rawValue) }
                if d.store == nil { Text("Local storage unavailable. Changes will not persist.").foregroundStyle(.red).padding(6) }
                content.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .frame(minWidth:900,minHeight:620)
        .ignoresSafeArea(.container,edges:d.section == .home ? .top : [])
        .background(d.theme.base.ignoresSafeArea()).foregroundStyle(d.theme.ink).tint(d.theme.accent)
        .preferredColorScheme(d.theme == .night ? .dark:.light)
        .onChange(of:d.section) { if d.section != .settings { d.panel = .theme } }
        .onChange(of:d.settings.prefs) { old,new in
            d.save()
            if d.quiet && old.hideDockOnStart != new.hideDockOnStart { d.applyDock() }
        }
        .onChange(of:d.theme) { if d.quiet { d.updateWallpaper() } }
        .onChange(of:d.prefs.searchShortcut) { d.registerSearch() }
        .onChange(of:d.prefs.nativeWallpaper) { d.syncDesktopImages() }
        .onChange(of:d.wallpaperScene) { if d.quiet { d.updateWallpaper() } }
        .alert("Stillroom",isPresented:Binding(get:{ d.message != nil },set:{ if !$0 { d.message = nil } })) {
            Button("OK") { d.message = nil }
        } message: { Text(d.message ?? "") }
    }
    var sidebar: some View {
        VStack(spacing:0) {
            PaneHeading(title:"Stillroom",brand:true)
            VStack(spacing:4) {
                ForEach(SectionID.sidebar) { dest in
                    NavigationRow(title:dest.rawValue,icon:dest.icon,selected:d.section == dest) { d.section = dest }
                }
            }.padding(12)
            Spacer(minLength:0)
        }.frame(width:182)
            .background(d.theme.ink.opacity(0.035).ignoresSafeArea())
    }
    @ViewBuilder var content: some View {
        switch d.section {
        case .home: Home().onExitCommand { if d.quiet && !d.search.isOpen { d.restoreDesktop() } }
        case .apps: Launcher()
        case .notes: Notes(book:d.notebook,prefs:d.prefs)
        case .settings: PreferencesView()
        }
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
                    if !d.prefs.hidden.isEmpty {
                        Button("Unhide all") { d.settings.prefs.hidden = [] }
                    }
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
                        Image(nsImage:d.homeIcon(for:item)).resizable().frame(width:42,height:42)
                        Text(item.name).lineLimit(1)
                    }.padding(6).frame(maxWidth:.infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).contextMenu {
                    Button(d.prefs.pins.contains(item.id) ? "Unpin":"Pin to Home") {
                        d.settings.prefs.togglePin(item.id)
                    }
                    Button("Hide") { d.settings.prefs.hidden.append(item.id); d.settings.prefs.removePin(item.id) }
                }
            }
        }.padding(.vertical,10)
    }
}
