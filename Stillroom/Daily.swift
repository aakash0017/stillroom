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

    // Keep the original rotation in sync on both sides of the reference date.
    // Count local calendar days so DST and sleep don't shift the changeover.
    func entry(at date:Date, zone:TimeZone = .current, offset:Int = 0) -> DailyEntry? {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = zone
        guard let reference = calendar.date(from:DateComponents(year:2026,month:12,day:29)),
              let days = calendar.dateComponents([.day],from:reference,to:calendar.startOfDay(for:date)).day
        else { return nil }
        let count = entries.count
        let index = (days % count + offset % count) % count
        return entries[index < 0 ? index + count : index]
    }
}
