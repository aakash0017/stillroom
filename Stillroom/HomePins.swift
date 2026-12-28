import SwiftUI

extension Desk {
    func homeIcon(for app: LocalApp) -> NSImage {
        let key = app.id as NSString
        if let cached = homeIcons.object(forKey:key) { return cached }
        let icon = NSWorkspace.shared.icon(forFile:app.id)
        icon.size = NSSize(width:128,height:128)
        homeIcons.setObject(icon,forKey:key)
        return icon
    }
    var homePins: [LocalApp] {
        prefs.pins.compactMap { path in
            guard !prefs.hidden.contains(path) else { return nil }
            return apps.first { $0.id == path }
        }
    }
}

struct DesktopPins: View {
    @EnvironmentObject var d: Desk
    @State private var page = 0
    let width: CGFloat
    let progress: Double
    let desktop: Bool
    var body: some View {
        let apps = d.homePins
        let size = max(1,Int((width - 90)/100))
        let last = max(0,(apps.count-1)/size)
        let current = min(page,last)
        let visible = Array(apps.dropFirst(current*size).prefix(size))
        HStack(alignment:.center,spacing:8) {
            if last > 0 { arrow("chevron.left",step:-1,from:current,enabled:current>0) }
            ForEach(Array(visible.enumerated()),id:\.element.id) { i,app in
                PinTile(app:app,desktop:desktop).arrival(progress,index:i)
            }
            if last > 0 { arrow("chevron.right",step:1,from:current,enabled:current<last) }
        }.buttonStyle(.plain).foregroundStyle(.white)
            .onChange(of:last) { page = min(page,last) }
    }
    func arrow(_ symbol:String,step:Int,from:Int,enabled:Bool) -> some View {
        Button { page = from+step } label: {
            Image(systemName:symbol).frame(width:30,height:30).background(.black.opacity(0.5),in:Circle())
        }.disabled(!enabled).opacity(enabled ? 1:0.35).accessibilityLabel(step<0 ? "Previous pins":"Next pins")
    }
}
private extension View {
    func arrival(_ progress:Double,index:Int) -> some View {
        let t = min(1,max(0,(progress-0.20-Double(min(index,9))*0.045)/0.39))
        let eased = 1-pow(1-t,3)
        return opacity(eased).offset(y:38*(1-eased)).scaleEffect(0.78+0.22*eased).allowsHitTesting(t>0.5)
    }
}
private struct PinCaption: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.tail)
            .shadow(color:.black.opacity(0.85),radius:2,y:1).shadow(color:.black.opacity(0.65),radius:5,y:1)
    }
}
private struct PinTile: View {
    @EnvironmentObject var d: Desk
    @Environment(\.accessibilityReduceMotion) var reduce
    let app: LocalApp
    let desktop: Bool
    @State private var over = false
    var body: some View {
        Button {
            d.launch(app)
        } label: {
            VStack(spacing:8) {
                Image(nsImage:d.homeIcon(for:app)).resizable().interpolation(.high)
                    .frame(width:58,height:58).shadow(color:.black.opacity(0.22),radius:4,y:3)
                    .scaleEffect(over && !reduce ? 1.12:1)
                PinCaption(text:app.name)
            }.frame(width:92).contentShape(Rectangle())
        }.help(app.name).onHover { over = $0 }.animation(.easeOut(duration:0.14),value:over)
            .contextMenu { Button("Unpin " + app.name) { d.library.prefs.togglePin(app.id) } }
    }
}
