import Foundation
import CoreGraphics
import ImageIO

@main struct Tests {
    static func main() throws {
        let folder = URL(fileURLWithPath:"Artwork",isDirectory:true)
        let calendar = try DailyCalendar(in:folder)
        assert(calendar.entries.count == 30 && Set(calendar.entries.map(\.fact)).count == 30)
        assert(Set(calendar.entries.map(\.motion)) == Set(Atmosphere.allCases))
        for item in calendar.entries {
            let url = folder.appendingPathComponent(item.id + ".png")
            guard let file = CGImageSourceCreateWithURL(url as CFURL,nil),
                  let image = CGImageSourceCreateImageAtIndex(file,0,nil),
                  image.width >= 1400 && image.width > image.height else { fatalError("Broken art file " + item.id) }
        }
        for region in ["America/Los_Angeles","Asia/Kolkata","Europe/London"] {
            var local = Calendar(identifier:.gregorian)
            local.timeZone = TimeZone(identifier:region)!
            let debut = local.date(from:DateComponents(year:2026,month:12,day:29))!
            assert(calendar.entry(at:debut.addingTimeInterval(-1),zone:local.timeZone) == nil)
            for day in 0..<400 {
                let start = local.date(byAdding:.day,value:day,to:debut)!
                let end = local.date(byAdding:.day,value:1,to:start)!.addingTimeInterval(-1)
                assert(calendar.entry(at:start,zone:local.timeZone) == calendar.entries[day%30])
                assert(calendar.entry(at:end,zone:local.timeZone) == calendar.entries[day%30])
            }
        }
        var preferences = Preferences()
        assert(preferences.wallpaperChoice == "Daily")
        preferences.wallpaperChoice = "Dunes"
        assert(preferences.wallpaperChoice == "Dunes" && preferences.dailyArt == false)
        preferences.wallpaperChoice = "Daily"
        assert(preferences.scene == "Dunes" && preferences.dailyArt == true)
        print("PASS • 30 local scenes, 8 effects, fixed wallpapers and 1,200 local midnights including daylight saving changes")
        let laptop = CGRect(x:0,y:0,width:1470,height:956)
        let notch = IslandLayout(frame:laptop,menuHeight:32,safeTop:32,leftEnd:645,rightStart:825,count:5)
        assert(notch.cameraWidth == 180 && notch.cap.midX == laptop.midX)
        assert(notch.cap.width == 268 && notch.cap.height == 32 && notch.cap.minY == laptop.maxY-32)
        assert(notch.cap.maxY == laptop.maxY && notch.tray.maxY == notch.cap.minY)
        assert(notch.cap.minX + notch.side == 645 && notch.cap.maxX - notch.side == 825)
        assert(notch.tray.maxY <= laptop.maxY - 32 && notch.slots == 5)
        let external = CGRect(x:-1024,y:-200,width:1024,height:768)
        let flat = IslandLayout(frame:external,menuHeight:24,safeTop:0,leftEnd:nil,rightStart:nil,count:15)
        assert(!flat.notched && flat.cap.minY == external.maxY - 24 && flat.cap.midX == external.midX)
        assert(flat.slots == 12 && external.contains(flat.cap) && external.contains(flat.tray))
        for count in 0...12 {
            let small = IslandLayout(frame:CGRect(x:90,y:20,width:600,height:480),menuHeight:20,safeTop:0,leftEnd:nil,rightStart:nil,count:count)
            assert(small.tray.width <= 580 && small.tray.width >= CGFloat(small.slots*42+264))
        }
        var islandState = IslandState()
        islandState.overCap = true
        assert(!islandState.canClose)
        islandState.overTray = true; islandState.overCap = false
        assert(!islandState.canClose)
        islandState.togglePin(); islandState.overTray = false
        assert(islandState.pinned && islandState.expanded && !islandState.canClose)
        islandState.dismiss(); assert(!islandState.pinned && !islandState.expanded && islandState.canClose)
        print("PASS • notch clearance, external monitor offsets, shortcut capacity, hover and pin states")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let store = try Store(at:root)
        var library = try store.read()
        assert(!library.prefs.hoverToOpen && library.prefs.grayscaleOnStart != false)
        assert(library.prefs.searchShortcut != false && library.prefs.nativeWallpaper != false)
        assert(library.prefs.displayLevels == DisplayLevels())
        library.prefs.displayLevels = DisplayLevels(dim:0.12,warmth:0.24,contrast:1.13)
        library.prefs.grayscaleOnStart = false
        library.prefs.nativeWallpaper = true
        library.prefs.hideDockOnStart = false
        library.prefs.startOnOpen = true
        library.prefs.searchShortcut = false
        library.prefs.islandHover = true
        let now = Date()
        var clock = FocusClock()
        clock.reset(5)
        clock.toggle(now)
        clock.refresh(now.addingTimeInterval(45))
        assert(clock.time == "04:15")
        clock.toggle(now.addingTimeInterval(45))
        clock.refresh(now.addingTimeInterval(60))
        assert(clock.time == "04:15")
        clock.toggle(now.addingTimeInterval(70))
        clock.refresh(now.addingTimeInterval(325))
        assert(!clock.running && clock.remaining == 0)
        let source = root.appendingPathComponent("sample.pdf")
        var rect = CGRect(x:0,y:0,width:100,height:150)
        let pdf = CGContext(source as CFURL,mediaBox:&rect,nil)!
        for _ in 1...3 { pdf.beginPDFPage(nil); pdf.fill(rect); pdf.endPDFPage() }
        pdf.closePDF()
        var book = try store.addPDF(source)
        assert(book.pages == 3 && store.file(book) != source)
        book.bookmarks.insert(2)
        let mark = Mark(color:"Graphite",size:4,points:[CGPoint(x:0.1,y:0.8)])
        book.marks[2] = [mark]
        library.books.append(book)
        library.notes = [Note(text:"First line\nSecond line")]
        library.sketches = [Sketch(title:"Tree",marks:[mark])]
        library.prefs.auto = true
        library.prefs.dayLook = .pine
        library.prefs.hidden = ["Hidden"]
        library.prefs.togglePin("Hidden")
        assert(library.prefs.pins.isEmpty)
        library.prefs.togglePin("First")
        library.prefs.togglePin("Second")
        library.prefs.togglePin("First")
        assert(library.prefs.pins == ["Second"])
        library.prefs.togglePin("First")
        assert(library.prefs.pins == ["Second","First"])
        try store.write(library)
        let restored = try store.read()
        assert(restored.prefs == library.prefs)
        assert(restored.books.first?.marks[2]?.first?.id == mark.id)
        assert(restored.books.first?.bookmarks == [2])
        assert(restored.notes.first?.title == "First line")
        assert(restored.sketches.first?.marks.count == 1)
        let noon = Calendar.current.date(bySettingHour:12,minute:0,second:0,of:now)!
        assert(restored.prefs.theme(at:noon) == .pine)
        assert(restored.prefs.theme(at:noon.addingTimeInterval(36000)) == .night)
        do { _ = try store.addPDF(URL(string:"https://example.invalid/test.pdf")!); fatalError("non-file URL accepted") }
        catch ImportIssue.local {}
        for i in 0...2 {
            for t in 0...255 {
                let x = Float(t)/255
                assert(Ramp.adjust(x,channel:i,dim:0,warmth:0,contrast:1) == x)
                let tinted = Ramp.adjust(x,channel:i,dim:0.06,warmth:0.34,contrast:1.1)
                assert((0...1).contains(tinted))
            }
        }
        let pale = (0...2).map { Ramp.adjust(1,channel:$0,dim:0.06,warmth:0.34,contrast:1.1) }
        assert(pale[0] > pale[1] && pale[1] > pale[2])
        var rule = AppRule(id:"local.example",name:"Example")
        assert(rule.reason(at:noon,focusing:true) != nil)
        assert(rule.reason(at:noon,focusing:false) == nil)
        rule.daily = true; rule.minutes = 1
        for _ in 0..<59 { assert(rule.tick(at:noon,focusing:false,active:true) == nil) }
        assert(rule.tick(at:noon,focusing:false,active:false) == nil)
        assert(rule.tick(at:noon,focusing:false,active:true) == "Daily limit reached")
        rule.passUntil = noon.addingTimeInterval(300)
        assert(rule.reason(at:noon,focusing:true) == nil)
        assert(rule.reason(at:noon.addingTimeInterval(300),focusing:false) != nil)
        assert(rule.tick(at:noon.addingTimeInterval(86400),focusing:false,active:true) == nil)
        assert(rule.seconds == 1)
        rule.passUntil = nil; rule.scheduled = true
        assert(rule.reason(at:noon.addingTimeInterval(11*3600),focusing:false) != nil)
        assert(rule.reason(at:noon.addingTimeInterval(-8*3600),focusing:false) != nil)
        assert(rule.reason(at:noon,focusing:false) == nil)
        rule.from = 9; rule.until = 17
        assert(rule.reason(at:noon,focusing:false) != nil)
        assert(!LimitSettings.allowed("local.stillroom.desk") && !LimitSettings.allowed("com.apple.finder"))
        var state = HardwareState()
        assert(state.empty)
        state.rates[10] = 12
        state.lights[10] = 0.6
        state.flags[.uniformity] = [55:true,56:false]
        let snapshot = try JSONDecoder().decode(HardwareState.self,from:JSONEncoder().encode(state))
        assert(snapshot.rates[10] == 12 && snapshot.flags[.uniformity]?[55] == true && snapshot.lights[10] == 0.6)
        assert(restored.limits == nil)
        library.limits = LimitSettings(enabled:true,rules:[rule])
        try store.write(library)
        let updated = try store.read()
        assert(updated.limits == library.limits)
        print("PASS • app rules, idle exclusion, day rollover, overnight schedule, five-minute pass, settings persistence, recovery snapshots")
        print("PASS • display ramp bounds, neutral identity, warm profile")
        print("PASS • focus clock, PDF import, annotations, bookmarks, notes, drawings, preferences, themes, non-file rejection")
    }
}
