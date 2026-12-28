import Foundation
import Combine

struct Note: Identifiable, Codable, Equatable {
    var id = UUID()
    var text = ""
    var updated = Date()
    var title: String {
        let first = text.split(whereSeparator:\.isNewline).first.map(String.init) ?? ""
        return first.trimmingCharacters(in:.whitespaces).isEmpty ? "Untitled" : String(first.prefix(80))
    }
}

struct AppSettings: Codable, Equatable {
    var prefs = Preferences()
}

struct Store {
    let root: URL
    private var settingsURL: URL { root.appendingPathComponent("Settings.json") }
    private var notesURL: URL { root.appendingPathComponent("Notes.json") }
    private var legacyURL: URL { root.appendingPathComponent("Library.json") }

    init(at root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var location = root
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try location.setResourceValues(flags)
    }

    func read() throws -> AppSettings {
        let decoder = JSONDecoder()
        if FileManager.default.fileExists(atPath:settingsURL.path) {
            return try decoder.decode(AppSettings.self,from:Data(contentsOf:settingsURL))
        }
        // Import only the settings. Earlier versions keep the user's documents
        // in the same JSON file as preferences, so never write back to that file.
        guard FileManager.default.fileExists(atPath:legacyURL.path) else { return AppSettings() }
        let migrated = try decoder.decode(AppSettings.self,from:Data(contentsOf:legacyURL))
        try write(migrated)
        return migrated
    }

    func write(_ settings: AppSettings) throws {
        try JSONEncoder().encode(settings).write(to:settingsURL,options:.atomic)
    }

    func readNotes() throws -> [Note] {
        let decoder = JSONDecoder()
        if FileManager.default.fileExists(atPath:notesURL.path) {
            return try decoder.decode([Note].self,from:Data(contentsOf:notesURL))
        }
        guard FileManager.default.fileExists(atPath:legacyURL.path) else { return [] }
        struct LegacyNotes:Decodable { let notes:[Note] }
        let notes = try decoder.decode(LegacyNotes.self,from:Data(contentsOf:legacyURL)).notes
        try writeNotes(notes)
        return notes
    }

    func writeNotes(_ notes:[Note]) throws {
        try JSONEncoder().encode(notes).write(to:notesURL,options:.atomic)
    }
}

@MainActor final class Notebook: ObservableObject {
    @Published private(set) var notes: [Note] = []
    @Published private(set) var selectedID: UUID?
    @Published var query = ""
    @Published private(set) var saveIssue: String?
    private(set) var composeID: UUID?
    private var store: Store?
    private let writer = DispatchQueue(label:"local.stillroom.notes",qos:.utility)
    private var pending: DispatchWorkItem?
    private var revision = 0

    var available:Bool { store != nil }
    var selected:Note? { notes.first { $0.id == selectedID } }
    var matches:[Note] {
        let term = query.trimmingCharacters(in:.whitespacesAndNewlines)
        return term.isEmpty ? notes : notes.filter { $0.text.localizedCaseInsensitiveContains(term) }
    }
    func load(_ store:Store) throws {
        notes = try store.readNotes()
        selectedID = notes.first?.id
        self.store = store
    }
    func select(_ id:UUID) {
        guard selectedID != id, notes.contains(where:{ $0.id == id }) else { return }
        composeID = nil
        selectedID = id
    }
    func create() {
        guard available else { return }
        let note = Note()
        query = ""
        notes.insert(note,at:0)
        composeID = note.id
        selectedID = note.id
        scheduleSave()
    }
    func edit(_ id:UUID, text:String) {
        // Always address the editor's own note, including during a fast switch.
        guard let i = notes.firstIndex(where:{ $0.id == id }), notes[i].text != text else { return }
        var note = notes[i]
        note.text = text
        note.updated = Date()
        notes[i] = note
        scheduleSave()
    }
    func remove(_ id:UUID) {
        guard let i = notes.firstIndex(where:{ $0.id == id }) else { return }
        notes.remove(at:i)
        if selectedID == id {
            composeID = nil
            selectedID = matches.first?.id ?? notes.first?.id
        }
        scheduleSave()
    }
    private func scheduleSave() {
        guard let store else { return }
        pending?.cancel()
        revision += 1
        let version = revision
        let snapshot = notes
        let work = DispatchWorkItem { [weak self] in
            let issue: String?
            do { try store.writeNotes(snapshot); issue = nil }
            catch { issue = error.localizedDescription }
            DispatchQueue.main.async {
                guard let self, self.revision == version else { return }
                if issue == nil { self.pending = nil }
                self.saveIssue = issue
            }
        }
        pending = work
        writer.asyncAfter(deadline:.now() + .milliseconds(200),execute:work)
    }
    // Drain only at close or quit. Selecting another note never waits on disk.
    func flush() {
        guard let store, let pending else { return }
        pending.cancel()
        revision += 1
        let snapshot = notes
        do {
            try writer.sync { try store.writeNotes(snapshot) }
            self.pending = nil
            saveIssue = nil
        } catch { saveIssue = error.localizedDescription }
    }
}

enum SectionID: String, CaseIterable, Identifiable, Codable {
    case home = "Home", apps = "Apps", notes = "Notes", settings = "Settings"
    static let sidebar: [SectionID] = [.home, .notes, .settings]
    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        // A retired opening view must not prevent the rest of the settings loading.
        self = SectionID(rawValue:name) ?? .home
    }
    var icon: String {
        switch self {
        case .home: "house"
        case .apps: "square.grid.2x2"
        case .notes: "square.and.pencil"
        case .settings: "gearshape"
        }
    }
}

enum SettingsPage: String, CaseIterable {
    case theme = "Theme", keyboard = "Keyboard", about = "About"
}

enum Look: String, CaseIterable, Codable {
    case linen = "Linen", pine = "Pine", graphite = "Graphite", night = "Night"
}

struct Preferences: Codable, Equatable {
    var look = Look.linen
    var auto = false
    var morning = 7, evening = 19
    var dayLook = Look.linen, nightLook = Look.night
    var scene = "Hills"
    // Optional keys let older libraries keep every existing preference and pin.
    var dailyArt:Bool?
    var dailyMotion:Bool?
    var dailyFacts:Bool?
    var dailyOffset:Int?
    var wallpaperChoice:String {
        get { dailyArt == false ? scene : "Daily" }
        set {
            dailyArt = newValue == "Daily"
            if dailyArt == false { scene = newValue }
        }
    }
    var military = false
    func homeTime(at date:Date) -> String {
        let parts = Calendar.current.dateComponents([.hour,.minute],from:date)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        if military { return String(format:"%02d:%02d",hour,minute) }
        return String(format:"%d:%02d",hour % 12 == 0 ? 12 : hour % 12,minute)
    }
    var start = SectionID.home
    var typeSize = 18.0, spacing = 1.0
    var face = "Serif"
    var pins = [String](), hidden = [String]()
    var pinPositions: [String:CGPoint]?
    mutating func removePin(_ id:String) {
        pins.removeAll { $0 == id }
        pinPositions?[id] = nil
        if pinPositions?.isEmpty == true { pinPositions = nil }
    }
    mutating func togglePin(_ id:String) {
        if pins.contains(id) { removePin(id) }
        else if !hidden.contains(id) { pins.append(id) }
    }
    var searchShortcut:Bool?
    var nativeWallpaper:Bool?
    // Keep the former storage key so saved profiles survive the upgrade.
    var paperLevels:DisplayLevels?
    var themeLevels:[String:DisplayLevels]?
    var grayscaleOnStart:Bool?
    var hideDockOnStart:Bool?
    var startOnOpen:Bool?
    subscript(levelsFor look:Look) -> DisplayLevels {
        get { themeLevels?[look.rawValue] ?? look.defaultLevels }
        set {
            var saved = themeLevels ?? [:]
            saved[look.rawValue] = newValue == look.defaultLevels ? nil : newValue
            themeLevels = saved.isEmpty ? nil : saved
        }
    }
    mutating func migrateDisplayLevels(at date:Date) {
        // Preserve an existing custom adjustment for the active theme. The
        // former shared defaults should not override the new theme presets.
        guard let previous = paperLevels else { return }
        let active = theme(at:date)
        if previous != DisplayLevels(), themeLevels?[active.rawValue] == nil {
            self[levelsFor:active] = previous
        }
        paperLevels = nil
    }
    func displayProfile(at date:Date) -> DisplayProfile {
        let active = theme(at:date)
        return DisplayProfile(look:active,levels:self[levelsFor:active],grayscale:grayscaleOnStart != false)
    }
    private func isDay(_ now:Date) -> Bool {
        let hour = Calendar.current.component(.hour, from:now)
        return morning < evening ? (morning..<evening).contains(hour) : hour >= morning || hour < evening
    }
    func theme(at now:Date) -> Look {
        auto ? (isDay(now) ? dayLook : nightLook) : look
    }
    mutating func chooseTheme(_ newLook:Look,at now:Date) {
        if !auto { look = newLook }
        else if isDay(now) { dayLook = newLook }
        else { nightLook = newLook }
    }
}

struct DisplayLevels:Codable,Equatable {
    // Inverse of the software dimming factor used by Ramp.adjust.
    static let brightnessRange = 0.55...1.0
    var brightness:Double {
        get { 1 - dim * 0.45 }
        set { dim = min(1,max(0,(1-newValue)/0.45)) }
    }
    var dim:Double = 0.06
    var warmth:Double = 0.34
    var contrast:Double = 1.10
}
