import Foundation

enum Atmosphere: String, Codable, CaseIterable {
    case dust, water, leaves, snow, birds, light, rain, petals
}

struct DailyEntry: Decodable, Equatable, Identifiable {
    let id, title, category, fact, source: String
    let url: URL
    let motion: Atmosphere
    var scene:String { "Daily-" + id }
}

struct DailyCalendar {
    let entries:[DailyEntry]

    init(in folder:URL) throws {
        let data = try Data(contentsOf:folder.appendingPathComponent("Daily.json"))
        entries = try JSONDecoder().decode([DailyEntry].self, from:data)
        guard !entries.isEmpty, entries.enumerated().allSatisfy({ index, item in
            item.id == String(format:"%02d",index+1) && item.url.scheme == "https"
                && !item.fact.isEmpty && !item.title.isEmpty
        }) else { throw CocoaError(.fileReadCorruptFile) }
    }

    // The collection debuts the day after this release. Arithmetic on civil
    // dates keeps a full day per picture, even over DST, sleep and relaunch.
    func entry(at date:Date, zone:TimeZone = .current) -> DailyEntry? {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = zone
        guard let first = calendar.date(from:DateComponents(year:2026,month:12,day:29)),
              let days = calendar.dateComponents([.day],from:first,to:calendar.startOfDay(for:date)).day,
              days >= 0 else { return nil }
        return entries[days % entries.count]
    }
}
