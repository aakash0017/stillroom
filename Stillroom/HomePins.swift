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
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var page = 0
    @GestureState private var drag: PinDrag?
    let size: CGSize
    let progress: Double

    private struct PinDrag {
        let id: String
        let center: CGPoint
    }

    var body: some View {
        let apps = d.homePins
        let ids = apps.map(\.id)
        let layout = PinLayout(size:size,ids:ids,prefs:d.prefs,page:page)
        let preview = drag.map { move in
            let proposed = layout.moved(move.id,to:move.center,in:d.prefs)
            return PinLayout(size:size,ids:ids,prefs:proposed,page:layout.page)
        } ?? layout
        ZStack(alignment:.topLeading) {
            if let drag, let slot = preview.points[drag.id] {
                RoundedRectangle(cornerRadius:15,style:.continuous)
                    .fill(.white.opacity(0.13))
                    .overlay { RoundedRectangle(cornerRadius:15).strokeBorder(.white.opacity(0.72),style:StrokeStyle(lineWidth:1.5,dash:[5,4])) }
                    .frame(width:82,height:88).position(slot)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            ForEach(Array(apps.enumerated()),id:\.element.id) { index,app in
                if let origin = layout.points[app.id] {
                    let moving = drag?.id == app.id
                    let center = (moving ? drag?.center : preview.points[app.id]) ?? origin
                    PinTile(app:app,moving:moving)
                        .gesture(interaction(app,origin:origin,layout:layout))
                        .contextMenu { actions(app,layout:layout) }
                        .arrival(progress,index:index)
                        .position(center)
                        .zIndex(moving ? 1:0)
                        .animation(moving || reduce ? nil : .easeOut(duration:0.16),value:center)
                }
            }
            if layout.lastPage > 0 {
                arrow(-1,enabled:layout.page>0).position(x:layout.firstX-69,y:layout.rowY)
                let shown = min(layout.capacity,layout.row.count-layout.page*layout.capacity)
                arrow(1,enabled:layout.page<layout.lastPage)
                    .position(x:layout.firstX+CGFloat(shown-1)*PinLayout.step+69,y:layout.rowY)
            }
        }
        .frame(width:size.width,height:size.height,alignment:.topLeading)
        .coordinateSpace(name:"Home pins")
        .buttonStyle(.plain).foregroundStyle(.white)
        .onChange(of:layout.lastPage) { page = layout.page }
    }

    // Keep pointer movement local to this screen. Only the final drop changes
    // saved settings, and a completed drag can never also trigger a launch.
    private func interaction(_ app:LocalApp,origin:CGPoint,layout:PinLayout) -> some Gesture {
        func center(_ value:DragGesture.Value) -> CGPoint {
            CGPoint(x:origin.x+value.translation.width,y:origin.y+value.translation.height)
        }
        let move = DragGesture(minimumDistance:5,coordinateSpace:.named("Home pins"))
            .updating($drag) { value,state,_ in
                state = PinDrag(id:app.id,center:center(value))
            }
            .onEnded { value in
                d.settings.prefs = layout.moved(app.id,to:center(value),in:d.prefs)
            }
        return move.exclusively(before:TapGesture().onEnded { d.launch(app) })
    }

    @ViewBuilder private func actions(_ app:LocalApp,layout:PinLayout) -> some View {
        if let index = layout.row.firstIndex(of:app.id) {
            ForEach([-1,1],id:\.self) { step in
                Button(step < 0 ? "Move left":"Move right") {
                    d.settings.prefs = layout.inserted(app.id,at:index+step,in:d.prefs)
                    page = (index+step)/layout.capacity
                }.disabled(!layout.row.indices.contains(index+step))
            }
        } else {
            Button("Return to row") {
                d.settings.prefs = layout.inserted(app.id,at:layout.row.count,in:d.prefs)
                page = layout.row.count/layout.capacity
            }
        }
        if d.prefs.pinPositions?.isEmpty == false {
            Button("Return all to row") { d.settings.prefs.pinPositions = nil; page = 0 }
        }
        Divider()
        Button("Unpin " + app.name) { d.settings.prefs.removePin(app.id) }
    }

    private func arrow(_ step:Int,enabled:Bool) -> some View {
        Button { page += step } label: {
            Image(systemName:step<0 ? "chevron.left":"chevron.right")
                .frame(width:30,height:30).background(.black.opacity(0.5),in:Circle())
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
    let moving: Bool
    @State private var over = false
    var body: some View {
        VStack(spacing:8) {
            Image(nsImage:d.homeIcon(for:app)).resizable().interpolation(.high)
                .frame(width:58,height:58).shadow(color:.black.opacity(0.22),radius:4,y:3)
                .scaleEffect((moving || over) && !reduce ? 1.12:1)
            PinCaption(text:app.name)
        }
        .frame(width:92).contentShape(Rectangle())
        .help(app.name + " · Drag to move")
        .onHover { over = $0 }.animation(.easeOut(duration:0.14),value:over)
        .accessibilityElement(children:.ignore).accessibilityLabel(app.name)
        .accessibilityAddTraits(.isButton).accessibilityAction { d.launch(app) }
    }
}
