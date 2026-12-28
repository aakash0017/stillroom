import Foundation
import CoreGraphics

struct Note: Identifiable, Codable {
    var id = UUID()
    var text = ""
    var updated = Date()
    var title: String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return first.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled" : String(first.prefix(80))
    }
}

struct Book: Identifiable, Codable {
    var id = UUID()
    var title: String
    var pages: Int
    var page = 1
    var bookmarks: Set<Int> = []
    var marks = [Int:[Mark]]()
}

struct Library: Codable {
    var notes: [Note] = []
    var books: [Book] = []
    var minutes = 25
    var prefs = Preferences()
    var sketches = [Sketch]()
    var usage = [String:Int]()
    var usageDay = Date()
    var limits: LimitSettings?
}

enum ImportIssue: String, LocalizedError {
    case local = "Choose a PDF stored on this Mac."
    case invalid = "This PDF is empty, damaged or password protected."
    var errorDescription: String? { rawValue }
}

struct Store {
    let root: URL
    var index: URL { root.appendingPathComponent("Library.json") }
    func file(_ book: Book) -> URL { root.appendingPathComponent(book.id.uuidString + ".pdf") }

    init(at root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var location = root
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try location.setResourceValues(flags)
    }

    func read() throws -> Library {
        if !FileManager.default.fileExists(atPath: index.path) { return Library() }
        return try JSONDecoder().decode(Library.self, from: Data(contentsOf: index))
    }

    func write(_ library: Library) throws {
        try JSONEncoder().encode(library).write(to: index, options: .atomic)
    }

    func addPDF(_ source: URL) throws -> Book {
        guard source.isFileURL else { throw ImportIssue.local }
        let info = try source.resourceValues(forKeys: [.isRegularFileKey, .isUbiquitousItemKey,
            .volumeIsLocalKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              info.isUbiquitousItem != true, info.volumeIsLocal == true else { throw ImportIssue.local }
        var book = Book(title: source.deletingPathExtension().lastPathComponent, pages: 0)
        let destination = file(book)
        try FileManager.default.copyItem(at: source, to: destination)
        guard let doc = CGPDFDocument(destination as CFURL), doc.isUnlocked,
              doc.numberOfPages > 0, doc.page(at: 1) != nil else {
            try? FileManager.default.removeItem(at: destination)
            throw ImportIssue.invalid
        }
        book.pages = doc.numberOfPages
        return book
    }
}

struct FocusClock {
    var duration = 25 * 60
    private(set) var remaining = 25 * 60
    private(set) var deadline: Date?
    var running: Bool { deadline != nil }

    mutating func reset(_ minutes: Int) {
        duration = minutes * 60
        remaining = duration
        deadline = nil
    }
    mutating func refresh(_ now: Date) {
        guard let deadline else { return }
        remaining = max(0, min(duration, Int(ceil(deadline.timeIntervalSince(now)))))
        if remaining == 0 { self.deadline = nil }
    }
    mutating func toggle(_ now: Date) {
        if running {
            refresh(now)
            deadline = nil
        } else {
            if remaining == 0 { remaining = duration }
            deadline = now.addingTimeInterval(Double(remaining))
        }
    }
    var time: String { String(format: "%02d:%02d", remaining/60, remaining%60) }
}

enum SectionID: String, CaseIterable, Identifiable, Codable {
    case home = "Home", apps = "Apps", library = "Library", notes = "Notes", sketches = "Sketchbook", focus = "Focus", music = "Audio", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: "house"
        case .apps: "square.grid.2x2"
        case .library: "books.vertical"
        case .notes: "square.and.pencil"
        case .sketches: "pencil.and.scribble"
        case .focus: "timer"
        case .music: "music.note"
        case .settings: "gearshape"
        }
    }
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
    // Optional keys let 0.6 libraries keep every existing preference and pin.
    var dailyArt:Bool?
    var dailyMotion:Bool?
    var dailyFacts:Bool?
    var wallpaperChoice:String {
        get { dailyArt == false ? scene : "Daily" }
        set {
            dailyArt = newValue == "Daily"
            if dailyArt == false { scene = newValue }
        }
    }
    var showTime = true, military = false, showRecent = true, showIcons = true
    var start = SectionID.home
    var compact = false, labels = true
    var dim = 0.0, gray = 0.0, contrast = 1.0, warmth = 0.0
    var typeSize = 18.0, spacing = 1.0
    var face = "Serif"
    var rule = "Dots"
    var spread = false, resume = true, tinted = true
    var breaks = false, breakEvery = 20, breakLength = 20
    var chime = true, hideSidebar = false
    var track = false
    var penSize = 3.0
    var pins = [String](), hidden = [String]()
    mutating func togglePin(_ id:String) {
        if pins.contains(id) { pins.removeAll { $0 == id } }
        else if !hidden.contains(id) { pins.append(id) }
    }
    var quickActions = true
    var islandEnabled:Bool?
    var islandHover:Bool?
    var searchShortcut:Bool?
    var nativeWallpaper:Bool?
    var hoverToOpen:Bool { islandHover == true }
    var globalKeys:Bool?
    var exceptions:[String]?
    // Keep the former storage key so saved profiles survive the upgrade.
    var paperLevels:DisplayLevels?
    var grayscaleOnStart:Bool?
    var hideDockOnStart:Bool?
    var startOnOpen:Bool?
    var displayLevels:DisplayLevels {
        get { paperLevels ?? DisplayLevels() }
        set { paperLevels = newValue }
    }
    var shelfCount:Int?
    var runningApps:Bool?
    var use24h: String { military ? "HH:mm" : "h:mm a" }
    func theme(at now: Date) -> Look {
        guard auto else { return look }
        let hour = Calendar.current.component(.hour, from: now)
        return (morning < evening ? (morning..<evening).contains(hour) :
            hour >= morning || hour < evening) ? dayLook : nightLook
    }
}
struct Mark: Codable, Identifiable {
    var id = UUID()
    var color: String
    var size: Double
    var points = [CGPoint]()
}
struct Sketch: Codable, Identifiable {
    var id = UUID()
    var title: String
    var marks = [Mark]()
}


struct DisplayLevels:Codable,Equatable {
    var dim:Double = 0.06
    var warmth:Double = 0.34
    var contrast:Double = 1.10
}
