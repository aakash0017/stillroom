import Foundation

struct AppRule: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    var focus = true
    var daily = false
    var minutes = 30
    var scheduled = false
    var from = 22
    var until = 7
    var date = Date()
    var seconds = 0
    var passUntil: Date?

    func used(at now: Date) -> Int {
        Calendar.current.isDate(date,inSameDayAs: now) ? seconds : 0
    }
    func reason(at now: Date, focusing: Bool) -> String? {
        if let passUntil, passUntil > now { return nil }
        if focus && focusing { return "Focus session" }
        let hour = Calendar.current.component(.hour, from:now)
        if scheduled && (from < until ? (from..<until).contains(hour) : hour >= from || hour < until) {
            return "Scheduled break"
        }
        if daily && used(at:now) >= minutes * 60 { return "Daily limit reached" }
        return nil
    }
    mutating func tick(at now:Date, focusing:Bool, active:Bool) -> String? {
        if !Calendar.current.isDate(date,inSameDayAs:now) { date = now; seconds = 0 }
        if daily && active && reason(at:now,focusing:focusing) == nil { seconds += 1 }
        return reason(at:now,focusing:focusing)
    }
}

struct LimitSettings: Codable, Equatable {
    var enabled = false
    var rules:[AppRule] = []
    static func allowed(_ id:String) -> Bool {
        !id.isEmpty && !["local.stillroom.desk","com.apple.finder","com.apple.systempreferences",
            "com.apple.ActivityMonitor","com.apple.loginwindow","com.apple.dock",
            "com.apple.SecurityAgent","com.apple.SystemUIServer"].contains(id)
    }
}
