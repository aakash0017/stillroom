import SwiftUI
import ImageIO

@MainActor final class DailyGallery {
    static let shared = DailyGallery()
    let folder:URL
    let calendar:DailyCalendar?
    private var cached:(id:String, bitmap:CGImage)?

    init() {
        folder = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Artwork",isDirectory:true)
        calendar = try? DailyCalendar(in:folder)
    }
    func url(for item:DailyEntry) -> URL {
        folder.appendingPathComponent(item.id + ".png")
    }
    func image(for item:DailyEntry) -> CGImage? {
        if cached?.id == item.id { return cached?.bitmap }
        guard let src = CGImageSourceCreateWithURL(url(for:item) as CFURL,nil),
              let decoded = CGImageSourceCreateImageAtIndex(src,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
        else { return nil }
        cached = (item.id, decoded)
        return decoded
    }
    func entry(named scene:String) -> DailyEntry? {
        calendar?.entries.first { $0.scene == scene }
    }
}

extension Desk {
    var today: DailyEntry? {
        guard prefs.dailyArt != false else { return nil }
        return DailyGallery.shared.calendar?.entry(at:now,offset:prefs.dailyOffset ?? 0)
    }
    var wallpaperScene:String { today?.scene ?? prefs.scene }
}

struct WallpaperSettings: View {
    @EnvironmentObject var d:Desk
    var body:some View {
        Picker("Wallpaper",selection:$d.settings.prefs.wallpaperChoice) {
            Text("Daily collection").tag("Daily")
            ForEach(["Hills","Dunes","Plain"],id:\.self) { Text($0).tag($0) }
        }
        if d.prefs.dailyArt != false {
            if let today = d.today, let collection = DailyGallery.shared.calendar {
                LabeledContent(today.title) {
                    Button("Next wallpaper") {
                        let count = collection.entries.count
                        let next = ((d.prefs.dailyOffset ?? 0) % count + 1) % count
                        d.settings.prefs.dailyOffset = next == 0 ? nil : next
                    }
                    .help("Change the picture and fact together. The next pair arrives at midnight.")
                }
            }
            Toggle("Animate the desktop",isOn:Binding(get:{ d.prefs.dailyMotion != false },set:{ d.settings.prefs.dailyMotion = $0 }))
            Toggle("Show the daily fact",isOn:Binding(get:{ d.prefs.dailyFacts != false },set:{ d.settings.prefs.dailyFacts = $0 }))
            Text(d.today == nil ? "Stillroom couldn’t load the daily collection. Your fixed wallpaper is shown instead." :
                 "The wallpaper and fact change at local midnight. Reduce Motion and Low Power Mode pause the animation.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct StillBackground:View {
    let image:CGImage
    var body:some View {
        GeometryReader { box in
            Image(decorative:image,scale:1)
                .resizable().interpolation(.high).scaledToFill()
                .frame(width:box.size.width,height:box.size.height).clipped()
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct LivingWallpaper:View {
    let item:DailyEntry
    let image:CGImage
    let look:Look
    var night:Bool { look == .night }
    let animate:Bool
    let arrival:Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        ZStack {
            StillBackground(image:image)
            if animate && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled {
                AtmosphereLayer(motion:item.motion)
            }
            // Protect the type without a visible boundary or title-bar strip.
            let ink = night ? Color(hex:0x111D21) : look.base
            LinearGradient(stops:[
                .init(color:ink.opacity(night ? 0.87 : 0.76),location:0),
                .init(color:ink.opacity(night ? 0.65 : 0.48),location:0.29),
                .init(color:ink.opacity(0),location:0.63)
            ],startPoint:.leading,endPoint:.trailing)
            if night { Color.black.opacity(0.19) }
            ink.opacity(0.16 * sin(.pi * arrival))
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct DailyCaption:View {
    let item:DailyEntry
    let unit:CGFloat
    let width:CGFloat
    var body:some View {
        VStack(alignment:.leading,spacing:8*unit) {
            HStack(spacing:8) {
                Rectangle().frame(width:20*unit,height:1)
                Text(item.category)
            }.font(.system(size:10.5*unit,weight:.semibold)).opacity(0.84)
            Text(item.title).font(.system(size:23*unit,weight:.medium,design:.serif))
            Text(item.fact).font(.system(size:14*unit,weight:.regular))
                .lineSpacing(3*unit).fixedSize(horizontal:false,vertical:true)
        }.frame(width:width,alignment:.leading)
            .help(item.source + "\n" + item.url.absoluteString)
            .accessibilityElement(children:.combine)
    }
}

// All movement is drawn independently in display coordinates. The wallpaper
// itself never stretches, pans or moves. Both Home surfaces share a time base.
private struct AtmosphereLayer:View {
    let motion:Atmosphere
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/24.0)) { tick in
            let seconds = tick.date.timeIntervalSinceReferenceDate
            Canvas(opaque:false, rendersAsynchronously:true) { context, size in
                Air.paint(motion,time:seconds,size:size,in:&context)
            }
        }
    }
}

enum Air {
    // Stable positions for each depth layer, regardless of frame cadence.
    private struct Speck {
        let x,y,z,phase,variation:Double
    }
    private static let samples:[Speck] = {
        var seed:UInt64 = 473091
        func random() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 32) / 4294967296
        }
        return (0..<144).map { _ in
            Speck(x:random(), y:random(), z:0.3+0.7*random(), phase:random()*2 * .pi, variation:random())
        }
    }()
    private static func wrap(_ x:Double) -> Double { x - floor(x) }

    static func paint(_ kind:Atmosphere,time t:Double,size:CGSize,in c:inout GraphicsContext) {
        let w = size.width, h = size.height
        guard w>0,h>0 else { return }
        let scale = max(0.7,min(1.8,w/1300))
        let n:Int
        switch kind {
        case .rain: n = 144
        case .snow: n = 85
        case .dust, .light: n = 38
        case .petals, .leaves: n = 20
        case .water: n = 54
        case .birds: n = 5
        }
        for (i,p) in samples.prefix(n).enumerated() {
            let z = p.z
            let angle = t*(0.53 + p.variation*0.31) + p.phase
            switch kind {
            case .rain:
                let fall = t*(0.49+0.51*z) + p.y
                let x = w*(1.1*wrap(p.x-0.095*fall)-0.05)
                let y = h*(1.06*wrap(fall)-0.03)
                let length = 19*z*scale
                var line = Path()
                line.move(to:CGPoint(x:x,y:y))
                line.addLine(to:CGPoint(x:x-length*0.16,y:y+length))
                c.stroke(line,with:.color(.white.opacity(0.21+0.23*z)),lineWidth:0.46+0.58*z)
            case .petals, .leaves:
                let drift = wrap(p.x+t*(0.013+0.022*z))
                let fall = wrap(p.y+t*(0.02+0.023*z))
                let x = w*(1.17*drift-0.08) + scale*24*sin(angle)
                let y = h*(fall*1.12-0.06) + scale*11*cos(angle*1.7)
                let length = (kind == .petals ? 9.0:13.0)*z*scale
                var local = c
                local.translateBy(x:x,y:y)
                local.rotate(by:.radians(angle*0.68+0.9*sin(angle)))
                let breadth = length*(0.12+0.48*abs(cos(angle*1.35)))
                var leaf = Path()
                leaf.move(to:CGPoint(x:-length*0.52,y:0))
                leaf.addQuadCurve(to:CGPoint(x:length*0.54,y:0),control:CGPoint(x:0,y:-breadth))
                leaf.addQuadCurve(to:CGPoint(x:-length*0.52,y:0),control:CGPoint(x:length*0.07,y:breadth))
                let hue = kind == .petals ? (i%3 == 0 ? 0xE1897A:0xFFF1DE) : (i%3 == 0 ? 0x9B573E:0x77592F)
                local.fill(leaf,with:.color(Color(hex:hue).opacity(0.35+z*0.38)))
            case .birds:
                let distance = wrap(t/54.0)
                let x = w*(1.40*distance - 0.22 + Double(i)*0.032)
                let y = h*(0.20 + 0.013*Double(abs(2-i)) + 0.03*sin(t*0.13) + 0.006*sin(angle))
                let r = scale*(3.8+3.4*z)
                let rise = r*(-0.36+0.43*sin(t*5.2+p.phase))
                var bird = Path()
                bird.move(to:CGPoint(x:x-r,y:y+rise))
                bird.addQuadCurve(to:CGPoint(x:x,y:y),control:CGPoint(x:x-r*0.3,y:y-r*0.62))
                bird.addQuadCurve(to:CGPoint(x:x+r,y:y+rise),control:CGPoint(x:x+r*0.3,y:y-r*0.62))
                c.stroke(bird,with:.color(Color(hex:0x1E3038).opacity(0.63)),lineWidth:scale*1.1)
            case .water:
                let wave = pow(max(0,sin(angle*1.63)),2)
                let x = w*p.x + 9*scale*sin(angle)
                let y = h*(0.76+p.y*0.24)+scale*2*cos(angle)
                let area = CGRect(x:x,y:y,width:scale*(5+25*wave)*z,height:scale*(0.55+p.y))
                c.fill(Path(ellipseIn:area),with:.color(.white.opacity(wave*0.44)))
            case .dust, .light, .snow:
                let snow = kind == .snow
                let drift = p.x + t*(snow ? 0.009 : 0.003)*z
                let rise = p.y + t*(snow ? 0.056 : -0.012)*z
                let x = w*(wrap(drift)*1.08-0.04) + scale*13*sin(angle)
                let y = h*(wrap(rise)*1.08-0.04) + scale*5*cos(angle)
                let point = CGPoint(x:x,y:y)
                let radius = (snow ? 2.2 : 1.85)*z*scale
                let glow = 0.5+0.5*sin(angle*1.66)
                let bright = Color(hex:snow ? 0xFFFFFF : 0xFFEBBB)
                if kind == .light {
                    let r = radius*6
                    let halo = Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
                    c.fill(halo,with:.radialGradient(Gradient(colors:[bright.opacity(glow*0.43),.clear]),center:point,startRadius:0,endRadius:r))
                }
                let dot = Path(ellipseIn:CGRect(x:x-radius,y:y-radius,width:2*radius,height:2*radius))
                c.fill(dot,with:.color(bright.opacity(snow ? 0.77 : 0.12+0.75*glow)))
            }
        }
    }
}
