import SwiftUI

// Procedural options for the three fixed landscapes.
struct Landscape: View {
    let scene:String
    let look:Look
    var arrival:Double = 0
    var body:some View {
        Canvas(opaque:true) { c,s in
            guard s.width > 0, s.height > 0 else { return }
            let w = s.width, h = s.height
            let night = look == .night, dunes = scene == "Dunes"
            let colors = (night ? [0x142536,0x526473,0xE7DAB7,0x4F626E,0x384F5E,0x233D4A,0x142C38,0x091D27] :
                         dunes ? [0xF3E6C9,0xF6CF9F,0xC5542E,0xD8AE85,0xC68B69,0xA9654A,0x824332,0x482D25] :
                         [look == .pine ? 0xDAE6DE:0xF3ECDC,0xF3DBB9,0xD46A42,0xB0BDAF,0x849E98,0x4F7875,0x285451,0x123532]).map { Color(hex:$0) }
            func fill(_ path:Path,_ i:Int) { c.fill(path,with:.color(colors[i])) }
            func gradient(_ path:Path,_ top:Color,_ bottom:Color,_ y1:CGFloat,_ y2:CGFloat) {
                c.fill(path,with:.linearGradient(.init(colors:[top,bottom]),startPoint:CGPoint(x:0,y:y1),endPoint:CGPoint(x:0,y:y2)))
            }
            func point(_ x:Double,_ y:Double)->CGPoint { CGPoint(x:x*w,y:y*h) }
            let bounds = CGRect(origin:.zero,size:s)
            if scene == "Plain" { c.fill(Path(bounds),with:.color(look.base)); return }
            gradient(Path(bounds),colors[0],colors[1],0,0.66*h)
            let radius = min(h*0.107,w*0.082)
            let phase = arrival*arrival*(3-2*arrival)
            let sun = point(0.702,0.312-0.052*phase)
            if arrival > 0 && arrival < 1 {
                let r = radius*(1+arrival*1.85)
                let halo = Path(ellipseIn:CGRect(x:sun.x-r,y:sun.y-r,width:r*2,height:r*2))
                let glow = colors[2].opacity(0.43*sin(arrival * .pi))
                c.fill(halo,with:.radialGradient(Gradient(colors:[glow,.clear]),center:sun,startRadius:radius,endRadius:r))
            }
            fill(Path(ellipseIn:CGRect(x:sun.x-radius,y:sun.y-radius,width:radius*2,height:radius*2)),2)
            var seed:UInt64 = 2984
            func random() -> Double {
                seed = seed &* 6364136223846793005 &+ 1
                return Double(seed >> 32) / 4294967296
            }
            if night {
                for _ in 0..<125 {
                    let p = point(random(),random()*0.41)
                    c.fill(Path(ellipseIn:CGRect(origin:p,size:CGSize(width:1.3,height:1.3))),with:.color(.white.opacity(0.15+random()*0.52)))
                }
            }
            // Broad contours, with finer edges on the nearer ridges.
            func ridge(_ samples:[Double],_ color:Int,_ baseline:Double,_ rough:Double) {
                var p = Path()
                p.move(to:point(0,baseline))
                var drift = 0.0
                for i in 0...720 {
                    let x = Double(i)/720, t = x*Double(samples.count-1)
                    let j = min(Int(t),samples.count-2), u = t-Double(j)
                    let k = u*u*(3-2*u)
                    let blend = dunes ? k : (u+k)/2
                    drift = drift*0.87 + (random()-0.5)*rough
                    let edge = dunes ? 0 : drift+0.002*sin(117*x)+0.004*sin(x*63+Double(color))
                    p.addLine(to:point(x,samples[j]*(1-blend)+samples[j+1]*blend+edge))
                }
                p.addLine(to:point(1,baseline)); p.closeSubpath()
                gradient(p,colors[color],colors[color].opacity(0.76),h*0.45,h*baseline)
            }
            ridge([0.49,0.465,0.51,0.48,0.53,0.46,0.49,0.425,0.37,0.425,0.466,0.437,0.49,0.442,0.485,0.411,0.385,0.35,0.39],3,0.66,0.006)
            ridge([0.45,0.49,0.51,0.56,0.545,0.567,0.54,0.505,0.548,0.535,0.509,0.46,0.498,0.45,0.41,0.435],4,0.67,0.005)
            ridge([0.5,0.537,0.575,0.558,0.588,0.62,0.608,0.63,0.585,0.567,0.523,0.542,0.487],5,0.68,0.004)
            if dunes {
                ridge([0.74,0.67,0.63,0.59,0.68,0.73,0.7,0.6,0.57],5,1,0)
                ridge([0.58,0.63,0.71,0.78,0.76,0.71,0.655],6,1,0)
                ridge([0.84,0.8,0.75,0.79,0.86,0.9,0.82],7,1,0)
            } else {
                let lake = CGRect(x:0,y:h*0.65,width:w,height:h*0.35)
                gradient(Path(lake),night ? colors[3]:Color(hex:0xD5D5B8),colors[5],h*0.65,h)
                for _ in 0..<500 {
                    let x = random(), y = random()
                    let light = abs(x-0.702) < (0.022+y*0.13)*random()
                    let p = point(x,0.65+y*0.35)
                    let stroke = CGRect(origin:p,size:CGSize(width:(0.002+random()*0.04)*w,height:0.45+y*0.95))
                    c.fill(Path(stroke),with:.color((light ? colors[1]:colors[6]).opacity(light ? 0.56:0.15)))
                }
                func peninsula(right:Bool,width:Double,water:Double,rise:Double,n:Int,tone:Int) {
                    var land = Path()
                    func location(_ t:Double,_ y:Double)->CGPoint { point(right ? 1-width*t:width*t,y) }
                    land.move(to:location(0,water))
                    for i in 0...n {
                        let t = Double(i)/Double(n)
                        let y = water-rise*pow(1-t,1.3)*(1+0.13*sin(11*t))
                        let p = location(t,y)
                        land.addLine(to:p)
                        let size = (0.002+rise*(0.12+0.46*random())*pow(1-t,0.7))*h
                        var tree = Path()
                        for step in 0..<4 {
                            let dy = size*Double(step)*0.17
                            let b = size*(0.068+0.035*Double(step))
                            tree.move(to:CGPoint(x:p.x,y:p.y-size+dy))
                            tree.addLine(to:CGPoint(x:p.x-b,y:p.y-size*0.48+dy))
                            tree.addLine(to:CGPoint(x:p.x+b,y:p.y-size*0.48+dy))
                            tree.closeSubpath()
                        }
                        fill(tree,tone)
                    }
                    land.closeSubpath(); fill(land,tone)
                }
                peninsula(right:true,width:0.46,water:0.676,rise:0.106,n:190,tone:6)
                peninsula(right:false,width:0.54,water:0.735,rise:0.16,n:212,tone:6)
                peninsula(right:true,width:0.31,water:0.855,rise:0.156,n:128,tone:7)
                ridge([0.73,0.8,0.85,0.86,0.932,0.945,0.964,0.925,0.872,0.84],7,1,0.003)
            }
            for (x,y,r) in [(0.565,0.328,7.0),(0.587,0.295,8.5),(0.609,0.307,5.5),(0.633,0.275,4.5)] {
                let p = point(x-0.088*phase,y-0.038*phase)
                var bird = Path()
                bird.move(to:CGPoint(x:p.x-r,y:p.y-r*0.42))
                bird.addQuadCurve(to:p,control:CGPoint(x:p.x-2,y:p.y-r*0.44))
                bird.addQuadCurve(to:CGPoint(x:p.x+r,y:p.y-r*0.5),control:CGPoint(x:p.x+2,y:p.y-r*0.51))
                c.stroke(bird,with:.color(colors[7]),lineWidth:1.4)
            }
        }.saturation(look == .graphite ? 0:1).accessibilityHidden(true)
    }
}

// Use the same framing as the desktop, with a little shading where macOS
// brings in its clock. The system supplies all text and authentication UI.
struct LockWallpaper: View {
    let look: Look
    let scene: String
    let image: CGImage?
    var body: some View {
        ZStack {
            if let image {
                StillBackground(image:image).saturation(look == .graphite ? 0:1)
            } else {
                Landscape(scene:scene,look:look,arrival:1)
            }
            LinearGradient(colors:[.black.opacity(0.29),.black.opacity(0.08),.black.opacity(0.18)],
                           startPoint:.top,endPoint:.bottom)
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct Home: View {
    @EnvironmentObject var d: Desk
    @Environment(\.accessibilityReduceMotion) var reduce
    var desktop = false
    var body: some View {
        if d.quiet, let start = d.quietStart, !reduce {
            // A finite schedule finishes on the final frame and stops redrawing.
            TimelineView(.explicit((0...60).map { start.addingTimeInterval(Double($0)/50) })) { context in
                HomeSurface(desktop:desktop,progress:min(1,max(0,context.date.timeIntervalSince(start)/1.2)))
            }
        } else {
            HomeSurface(desktop:desktop,progress:d.quiet ? 1:0)
        }
    }
}

private struct HomeControl: View {
    let icon:String
    let title:String
    let action:()->Void
    @State private var over = false
    var body:some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:16,weight:.medium))
                .frame(width:36,height:36)
                .background(.primary.opacity(over ? 0.09:0),in:Circle()).contentShape(Circle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
            .onHover { over = $0 }.animation(.easeOut(duration:0.14),value:over)
    }
}

struct HomeSurface: View {
    @EnvironmentObject var d:Desk
    @Environment(\.accessibilityReduceMotion) private var reduce
    let desktop:Bool
    let progress:Double
    var foreground: Color { d.theme == .night ? Color(hex:0xF2EEDC):d.theme.ink }
    var body:some View {
        GeometryReader { box in
            let unit = min(max(min(box.size.width/1090,box.size.height/700),0.8),1.5)
            let edge = max(34,box.size.width*0.067)
            let lift = sin(progress * .pi)
            let item = d.today
            let image = item.flatMap { DailyGallery.shared.image(for:$0) }
            ZStack(alignment:.topLeading) {
                if let item, let image {
                    LivingWallpaper(item:item,image:image,look:d.theme,
                                    animate:d.quiet && !d.screenLocked && d.prefs.dailyMotion != false,arrival:progress)
                        .saturation(d.theme == .graphite ? 0:1).ignoresSafeArea()
                } else {
                    Landscape(scene:d.prefs.scene,look:d.theme,arrival:progress)
                        .scaleEffect(1+0.026*lift).ignoresSafeArea()
                }
                if d.quiet && !d.homePins.isEmpty {
                    LinearGradient(colors:[.clear,.black.opacity(0.38)],startPoint:.top,endPoint:.bottom)
                        .frame(height:box.size.height*0.30).frame(maxHeight:.infinity,alignment:.bottom)
                        .opacity(progress).allowsHitTesting(false)
                }
                HStack(spacing:6) {
                    Spacer()
                    HStack(spacing:6) {
                        if d.quiet {
                            HomeControl(icon:"lock",title:"Lock Screen") { d.lockMac() }
                        }
                        HomeControl(icon:"magnifyingglass",title:d.searchShortcutActive ? "Search  ⌘Space":"Search  ⌘J") { d.search.toggle(d) }
                        HomeControl(icon:"gearshape",title:desktop ? "Settings":"Settings  ⌘,") {
                            d.panel = .theme
                            d.showDesk(.settings)
                        }
                    }.padding(.horizontal,item == nil ? 0:5)
                        .background(d.theme.base.opacity(item == nil ? 0:0.82),in:Capsule())
                }.font(.system(size:14,weight:.medium)).padding(.trailing,32).padding(.top,d.quiet ? 46:22)
                VStack(alignment:.leading,spacing:0) {
                    Text(d.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.system(size:16*unit,weight:.medium)).tracking(0.45*unit).opacity(0.84)
                    HStack(alignment:.firstTextBaseline,spacing:13*unit) {
                        Text(d.prefs.homeTime(at:d.now))
                            .font(.system(size:98*unit,weight:.regular,design:.serif)).tracking(-4*unit)
                        if !d.prefs.military { Text(timePart("a")).font(.system(size:15*unit,weight:.semibold)).tracking(1.2) }
                    }.padding(.leading,-3*unit)
                    if !d.quiet || progress < 0.23 {
                        Button { d.toggleQuiet() } label: {
                            HStack(spacing:10) {
                                Image(systemName:"play.fill").font(.system(size:12))
                                Text("Start").font(.system(size:16,weight:.semibold))
                            }.padding(.horizontal,29).frame(height:44)
                                .foregroundStyle(d.theme.base).background(d.theme.ink,in:Capsule())
                                .shadow(color:.black.opacity(0.13),radius:7,y:3)
                        }.help("Start Stillroom  ⇧⌘D").accessibilityLabel("Start Stillroom")
                            .padding(.top,15).allowsHitTesting(!d.quiet)
                            .scaleEffect(1-progress,anchor:.leading).opacity(max(0,1-progress/0.23))
                    }
                    if let item, image != nil, d.prefs.dailyFacts != false {
                        let reveal = d.quiet ? max(0,min(1,(progress-0.28)/0.6)) : 1
                        DailyCaption(item:item,unit:unit,width:min(392*unit,box.size.width*0.355))
                            .padding(.top,23*unit).opacity(reveal).offset(y:10*(1-reveal))
                    }
                }.offset(y:-9*lift).padding(.top,box.size.height*0.147).padding(.leading,edge)
                if d.quiet && !d.homePins.isEmpty {
                    DesktopPins(size:box.size,progress:progress)
                }
            }.buttonStyle(.plain).foregroundStyle(foreground).clipped()
                .overlay {
                    if d.quiet && d.screenLocked {
                        LockWallpaper(look:d.theme,scene:d.prefs.scene,image:image)
                            .transition(.opacity)
                    }
                }
                .animation(reduce || d.screenLocked ? nil : .easeOut(duration:0.36),value:d.screenLocked)
        }
    }
    func timePart(_ format:String) -> String {
        let f = DateFormatter(); f.dateFormat = format; return f.string(from:d.now)
    }
}
