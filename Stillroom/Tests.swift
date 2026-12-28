import Foundation
import CoreGraphics
import ImageIO

@main struct Tests {
    @MainActor static func main() throws {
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
            let reference = local.date(from:DateComponents(year:2026,month:12,day:29))!
            let before = reference.addingTimeInterval(-1)
            assert(calendar.entry(at:before,zone:local.timeZone) == calendar.entries.last)
            assert(calendar.entry(at:before,zone:local.timeZone,offset:1) == calendar.entries.first)
            assert(calendar.entry(at:reference,zone:local.timeZone,offset:1) == calendar.entries[1])
            for day in -400..<400 {
                let start = local.date(byAdding:.day,value:day,to:reference)!
                let end = local.date(byAdding:.day,value:1,to:start)!.addingTimeInterval(-1)
                for skip in [0,1,29,30] {
                    let expected = calendar.entries[(day + 420 + skip) % 30]
                    assert(calendar.entry(at:start,zone:local.timeZone,offset:skip) == expected)
                    assert(calendar.entry(at:end,zone:local.timeZone,offset:skip) == expected)
                }
            }
        }
        var preferences = Preferences()
        assert(preferences.wallpaperChoice == "Daily" && preferences.dailyFacts != false && preferences.dailyOffset == nil)
        preferences.wallpaperChoice = "Dunes"
        assert(preferences.wallpaperChoice == "Dunes" && preferences.dailyArt == false)
        preferences.wallpaperChoice = "Daily"
        assert(preferences.scene == "Dunes" && preferences.dailyArt == true)
        print("PASS • 30 local scenes, 8 effects, fixed wallpapers, skips and 2,400 local midnights including daylight saving changes")
        assert(SettingsPage.allCases.map(\.rawValue) == ["Theme","Keyboard","About"])
        var preview = DisplayLevels()
        for value in [0.55,0.75,0.93,1.0] {
            preview.brightness = value
            let actual = Ramp.adjust(1,channel:0,dim:preview.dim,warmth:preview.warmth,contrast:1)
            assert(abs(value - Double(actual)) < 0.0001)
        }
        let midnight = Calendar.current.startOfDay(for:Date())
        let afternoon = Calendar.current.date(bySettingHour:13,minute:5,second:0,of:midnight)!
        assert(preferences.homeTime(at:midnight) == "12:00" && preferences.homeTime(at:afternoon) == "1:05")
        preferences.military = true
        assert(preferences.homeTime(at:midnight) == "00:00" && preferences.homeTime(at:afternoon) == "13:05")
        try checkPins()
        try checkDisplayProfiles()
        checkLockPlan()
        assert(SectionID.allCases == [.home,.apps,.notes,.settings])
        assert(SectionID.sidebar == [.home,.notes,.settings])
        print("PASS • Home time, saved icon positions, row order and simplified navigation")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let store = try Store(at:root)
        var settings = try store.read()
        assert(settings.prefs.grayscaleOnStart != false)
        assert(settings.prefs.searchShortcut != false && settings.prefs.nativeWallpaper != false)
        assert(settings.prefs[levelsFor:.linen] == DisplayLevels())
        settings.prefs[levelsFor:.linen] = DisplayLevels(dim:0.12,warmth:0.24,contrast:1.13)
        settings.prefs.grayscaleOnStart = false
        settings.prefs.nativeWallpaper = true
        settings.prefs.hideDockOnStart = false
        settings.prefs.startOnOpen = true
        settings.prefs.searchShortcut = false
        settings.prefs.dailyOffset = 29
        let now = Date()
        settings.prefs.auto = true
        settings.prefs.dayLook = .pine
        settings.prefs.hidden = ["Hidden"]
        settings.prefs.togglePin("Hidden")
        assert(settings.prefs.pins.isEmpty)
        settings.prefs.togglePin("First")
        settings.prefs.togglePin("Second")
        settings.prefs.togglePin("First")
        assert(settings.prefs.pins == ["Second"])
        settings.prefs.togglePin("First")
        assert(settings.prefs.pins == ["Second","First"])
        try store.write(settings)
        let restored = try store.read()
        assert(restored.prefs == settings.prefs)
        let noon = Calendar.current.date(bySettingHour:12,minute:0,second:0,of:now)!
        assert(restored.prefs.theme(at:noon) == .pine)
        var schedule = restored.prefs
        schedule.chooseTheme(.graphite,at:noon)
        schedule.chooseTheme(.linen,at:noon.addingTimeInterval(36000))
        assert(schedule.dayLook == .graphite && schedule.nightLook == .linen && schedule.auto)
        schedule.auto = false
        schedule.chooseTheme(.night,at:noon)
        assert(schedule.look == .night && schedule.dayLook == .graphite)
        assert(restored.prefs.theme(at:noon.addingTimeInterval(36000)) == .night)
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
        var state = HardwareState()
        assert(state.empty)
        state.rates[10] = 12
        state.lights[10] = 0.6
        state.flags[.uniformity] = [55:true,56:false]
        let snapshot = try JSONDecoder().decode(HardwareState.self,from:JSONEncoder().encode(state))
        assert(snapshot.rates[10] == 12 && snapshot.flags[.uniformity]?[55] == true && snapshot.lights[10] == 0.6)
        print("PASS • settings persistence and recovery snapshots")
        print("PASS • display ramp bounds, neutral identity, warm profile")
        try checkNotebook(in:root)
        try checkUpgrade(in:root,saved:restored)
        print("PASS • old opening views, pins, preferences, retired rules and untouched legacy files")
    }

    static func checkDisplayProfiles() throws {
        let noon = Calendar.current.date(bySettingHour:12,minute:0,second:0,of:Date())!
        let late = Calendar.current.date(bySettingHour:23,minute:0,second:0,of:noon)!
        let linear = (0..<1024).map { Float($0)/1023 }
        let baseline = [linear,linear.map { $0 * 0.99 },linear.map { $0 * 0.96 }]
        var prefs = Preferences()
        var curves = [[[Float]]]()
        for look in Look.allCases {
            prefs.chooseTheme(look,at:noon)
            let profile = prefs.displayProfile(at:noon)
            let output = profile.curves(from:baseline)
            assert(profile.levels == look.defaultLevels)
            assert(output.allSatisfy { $0 == $0.sorted() && $0.allSatisfy { sample in (0...1).contains(sample) } })
            assert(!DisplayProfile.matches(baseline,output))
            assert(curves.allSatisfy { !DisplayProfile.matches(output,$0) })
            let quantized = output.map { channel in channel.map { ($0*255).rounded()/255 } }
            assert(DisplayProfile.matches(output,quantized))
            curves.append(output)
            switch look {
            case .linen: assert(profile.gains.x > profile.gains.y && profile.gains.y > profile.gains.z)
            case .pine: assert(profile.gains.y > profile.gains.x && profile.gains.y > profile.gains.z)
            case .graphite: assert(profile.gains.x < profile.gains.y && profile.gains.y < profile.gains.z)
            case .night: assert(profile.gains.x < 0.8 && profile.gains.z < 0.6)
            }
        }
        prefs.chooseTheme(.linen,at:noon)
        assert(prefs.displayProfile(at:noon).curves(from:baseline) == curves[0])
        let custom = DisplayLevels(dim:0.23,warmth:0.19,contrast:1.05)
        prefs[levelsFor:.pine] = custom
        prefs.grayscaleOnStart = false
        prefs.auto = true
        prefs.dayLook = .pine
        prefs.nightLook = .night
        let saved = try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(prefs))
        assert(saved.displayProfile(at:noon).levels == custom)
        assert(saved.displayProfile(at:late).levels == Look.night.defaultLevels)
        assert(!saved.displayProfile(at:late).grayscale && !saved.displayProfile(at:noon).grayscale)
        prefs[levelsFor:.pine] = Look.pine.defaultLevels
        assert(prefs.themeLevels == nil)
        prefs.paperLevels = DisplayLevels()
        prefs.migrateDisplayLevels(at:noon)
        assert(prefs.displayProfile(at:noon).levels == Look.pine.defaultLevels)
        prefs.paperLevels = custom
        prefs.migrateDisplayLevels(at:late)
        assert(prefs.paperLevels == nil && prefs.displayProfile(at:late).levels == custom)
        assert(prefs.displayProfile(at:noon).levels == Look.pine.defaultLevels)
        print("PASS • four RGB curves, calibrated input, readback, presets, custom levels, migration and schedule")
    }

    static func checkPins() throws {
        let large = CGSize(width:1470,height:956)
        let small = CGSize(width:900,height:620)
        var prefs = Preferences()
        prefs.pins = ["A","B","C","D","E","F"]
        func layout(_ size:CGSize,page:Int = 0) -> PinLayout {
            PinLayout(size:size,ids:prefs.pins,prefs:prefs,page:page)
        }
        let start = layout(large)
        prefs = start.moved("B",to:start.points["E"]!,in:prefs)
        assert(prefs.pins == ["A","C","D","E","B","F"])
        let preview = PinLayout(size:large,ids:start.row,prefs:prefs,page:0)
        assert(preview.points["B"] == start.points["E"] && preview.points["C"] == start.points["B"])
        let reordered = layout(large)
        prefs = reordered.moved("B",to:reordered.points["C"]!,in:prefs)
        assert(prefs.pins == start.row)
        let target = CGPoint(x:1090,y:320)
        for id in ["A","B","D"] {
            prefs = layout(large).moved(id,to:target,in:prefs)
        }
        assert(prefs.pinPositions?.count == 3)
        let reopened = try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(prefs))
        assert(reopened == prefs && layout(large).row == ["C","E","F"])
        for size in [large,small,CGSize(width:1280,height:800),CGSize(width:1024,height:768)] {
            let positions = Array(layout(size).points.values)
            assert(positions.count == prefs.pins.count)
            for (i,point) in positions.enumerated() {
                assert(CGRect(origin:.zero,size:size).insetBy(dx:46,dy:42).contains(point))
                for other in positions.dropFirst(i+1) {
                    assert(abs(point.x-other.x) >= 92 || abs(point.y-other.y) >= 88)
                }
            }
        }
        let placed = layout(large)
        prefs = placed.moved("A",to:placed.points["C"]!,in:prefs)
        assert(layout(large).row == ["A","C","E","F"] && prefs.pinPositions?["A"] == nil)
        prefs.togglePin("B")
        prefs.togglePin("D")
        assert(prefs.pinPositions == nil)
        prefs.pins = (0..<40).map(String.init)
        let second = layout(small,page:1)
        let ids = Array(prefs.pins.dropFirst(second.capacity).prefix(second.capacity))
        prefs = second.moved(ids[0],to:second.points[ids.last!]!,in:prefs)
        assert(prefs.pins[second.capacity*2-1] == ids[0] && prefs.pins[0] == "0")
        assert(layout(small,page:100).page == second.lastPage)
    }

    @MainActor static func checkNotebook(in root:URL) throws {
        let store = try Store(at:root.appendingPathComponent("Notebook"))
        let book = Notebook()
        try book.load(store)
        book.create()
        let first = book.selectedID!
        book.edit(first,text:"Field notes")
        book.query = "FIELD"
        assert(book.matches.map(\.id) == [first])
        book.create()
        let second = book.selectedID!
        assert(book.query.isEmpty && first != second)
        for i in 0..<200 {
            let id = i.isMultiple(of:2) ? first : second
            book.select(id)
            assert(book.selected?.id == id)
            book.edit(id,text:"Draft \(i)")
        }
        // A delayed edit from the old editor must always keep its original ID.
        book.edit(first,text:"Last edit")
        assert(book.selected?.text == "Draft 199")
        book.flush()
        let saved = try store.readNotes()
        assert(saved.map(\.text) == ["Draft 199","Last edit"])
        book.remove(second)
        assert(book.selectedID == first)
        book.flush()
        let reopened = try store.readNotes()
        assert(reopened == book.notes)
        print("PASS • note search, 200 switches, edit isolation, autosave on quit and removal")
    }

    static func checkLockPlan() {
        let main = CGRect(x:0,y:0,width:1470,height:956)
        let left = CGRect(x:-1920,y:-120,width:1920,height:1080)
        let above = CGRect(x:80,y:956,width:1200,height:1920)
        let layout = LockPlan(screens:[main,left,above,main,.zero],reduceMotion:false)
        assert(layout.frames == [main,left,above])
        assert(layout.duration > 0 && layout.duration <= 0.3)
        for plan in [LockPlan(screens:[],reduceMotion:false),LockPlan(screens:[main,left],reduceMotion:true)] {
            assert(plan.duration == 0 && plan.frames.isEmpty)
        }
        print("PASS • lock transition layout across extended, mirrored and rotated displays, and Reduce Motion")
    }

    static func checkUpgrade(in root:URL,saved:AppSettings) throws {
        let data = try JSONEncoder().encode(saved)
        var old = try JSONSerialization.jsonObject(with:data) as! [String:Any]
        var prefs = old["prefs"] as! [String:Any]
        prefs["islandHover"] = true
        prefs["track"] = true
        let notes = [Note(text:"Original title\nOne"),Note(text:"Second note")]
        old["notes"] = try JSONSerialization.jsonObject(with:JSONEncoder().encode(notes))
        old["books"] = [["title":"Archived book"]]
        old["sketches"] = [["title":"Archived drawing"]]
        old["limits"] = ["enabled":true,"rules":[["id":"local.test","daily":true,"seconds":600,"focus":true]]]

        // An upgrade from a separate settings file must also discard obsolete
        // keys, even if the user previously enabled rules.
        let currentStore = try Store(at:root.appendingPathComponent("PreviousSettings"))
        let settingsFile = currentStore.root.appendingPathComponent("Settings.json")
        try JSONSerialization.data(withJSONObject:["prefs":prefs,"limits":old["limits"]!]).write(to:settingsFile)
        let currentSettings = try currentStore.read()
        assert(currentSettings == saved)
        try currentStore.write(currentSettings)
        let currentJSON = try JSONSerialization.jsonObject(with:Data(contentsOf:settingsFile)) as! [String:Any]
        assert(Set(currentJSON.keys) == ["prefs"])

        for view in ["Library","Notes","Sketchbook","Focus","Audio","Home","Apps","Settings"] {
            let dir = root.appendingPathComponent(view)
            let store = try Store(at:dir)
            let legacy = dir.appendingPathComponent("Library.json")
            prefs["start"] = view
            old["prefs"] = prefs
            let original = try JSONSerialization.data(withJSONObject:old)
            try original.write(to:legacy)
            var migrated = try store.read()
            let imported = try store.readNotes()
            assert(imported == notes && imported[0].title == "Original title")
            try store.writeNotes([notes[1]])
            let afterEdit = try store.readNotes()
            assert(afterEdit == [notes[1]])
            try store.writeNotes([])
            let afterDelete = try store.readNotes()
            assert(afterDelete.isEmpty)
            var expected = saved
            expected.prefs.start = SectionID(rawValue:view) ?? .home
            assert(migrated == expected)
            migrated.prefs.togglePin("New pin")
            try store.write(migrated)
            let reopened = try store.read()
            assert(reopened == migrated)
            let after = try Data(contentsOf:legacy)
            assert(after == original)
            let current = try Data(contentsOf:dir.appendingPathComponent("Settings.json"))
            let stored = try JSONSerialization.jsonObject(with:current) as! [String:Any]
            assert(Set(stored.keys) == ["prefs"])
            let cleanPrefs = stored["prefs"] as! [String:Any]
            assert(cleanPrefs["track"] == nil && cleanPrefs["islandHover"] == nil)
        }
    }
}
