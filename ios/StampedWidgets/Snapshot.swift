import SwiftUI
import WidgetKit

// MARK: - What the app shares with its widgets

struct Snapshot: Codable {
    var updated: Double?
    var today: String?
    var theme: String?
    var colors: Palette?
    var book: String?
    var stamps: Int?
    var countries: Int?
    var places: Int?
    var since: Int?
    var thisYear: Int?
    var latest: [StampItem]?
    var memories: [StampItem]?
    var next: Trip?
    var bucket: [Wish]?
    var map: String?

    struct Palette: Codable {
        var frame: String?, frameInk: String?, page: String?, ink: String?, muted: String?, accent: String?, surface: String?
    }
    struct StampItem: Codable, Identifiable, Hashable {
        var id: String
        var place: String
        var cc: String?
        var country: String?
        var date: String
        var label: String?
        var img: String?
        var photo: String?
    }
    struct Trip: Codable, Hashable {
        var place: String
        var cc: String?
        var country: String?
        var date: String
        var set: String?
        var trip: String?
        var book: String?
        var img: String?
    }
    struct Wish: Codable, Identifiable, Hashable {
        var id: String
        var place: String
        var cc: String?
    }

    static let appGroup = "group.com.liamwinckel.stamped"
    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appendingPathComponent("Widget", isDirectory: true)
    }

    static func load() -> Snapshot? {
        guard let url = folder?.appendingPathComponent("snapshot.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static func image(_ name: String?) -> UIImage? {
        guard let name, let url = folder?.appendingPathComponent(name) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// Shown in the widget gallery before the app has shared anything.
    static let preview = Snapshot(
        today: nil, theme: "classic", colors: nil, book: "My Passport", stamps: 14, countries: 6, places: 11, since: 2019, thisYear: 4,
        latest: [StampItem(id: "a", place: "Lisbon", cc: "PT", country: "Portugal", date: "2025-05-12", label: "May 12, 2025"),
                 StampItem(id: "b", place: "Kyoto", cc: "JP", country: "Japan", date: "2025-04-02", label: "April 2, 2025"),
                 StampItem(id: "c", place: "Banff", cc: "CA", country: "Canada", date: "2024-08-19", label: "August 19, 2024"),
                 StampItem(id: "d", place: "Marrakech", cc: "MA", country: "Morocco", date: "2024-11-20", label: "November 20, 2024"),
                 StampItem(id: "e", place: "Reykjavík", cc: "IS", country: "Iceland", date: "2023-09-03", label: "September 3, 2023"),
                 StampItem(id: "f", place: "Mexico City", cc: "MX", country: "Mexico", date: "2023-02-14", label: "February 14, 2023")],
        memories: [StampItem(id: "m", place: "Kyoto", cc: "JP", country: "Japan", date: "2023-04-02", label: "April 2, 2023")],
        next: Trip(place: "Lisbon", cc: "PT", country: "Portugal", date: Day.iso(Day.add(Date(), 18)), set: Day.iso(Day.add(Date(), -12)), trip: "Portugal", book: nil),
        bucket: [Wish(id: "w", place: "Kyoto", cc: "JP")], map: nil)
}

// MARK: - Theme

struct Theme {
    let frame: Color, frameInk: Color, page: Color, ink: Color, muted: Color, accent: Color, surface: Color

    init(_ p: Snapshot.Palette?) {
        frame = Color(hex: p?.frame) ?? Color(red: 0.06, green: 0.16, blue: 0.36)
        frameInk = Color(hex: p?.frameInk) ?? Color(red: 0.95, green: 0.96, blue: 0.98)
        page = Color(hex: p?.page) ?? Color(red: 0.95, green: 0.96, blue: 0.98)
        ink = Color(hex: p?.ink) ?? Color(red: 0.08, green: 0.13, blue: 0.24)
        muted = Color(hex: p?.muted) ?? Color(red: 0.36, green: 0.42, blue: 0.52)
        accent = Color(hex: p?.accent) ?? Color(red: 0.91, green: 0.66, blue: 0.17)
        surface = Color(hex: p?.surface) ?? .white
    }
}

extension Color {
    init?(hex: String?) {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), h.hasPrefix("#") else { return nil }
        h.removeFirst()
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return nil }
        let rgb = h.count == 8 ? v >> 8 : v
        self.init(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}

// MARK: - Dates and small helpers

enum Day {
    static let cal = Calendar.current
    static func parse(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
    static func iso(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }
    static func add(_ d: Date, _ days: Int) -> Date { cal.date(byAdding: .day, value: days, to: d) ?? d }
    static func between(_ a: Date, _ b: Date) -> Int {
        cal.dateComponents([.day], from: cal.startOfDay(for: a), to: cal.startOfDay(for: b)).day ?? 0
    }
    static func short(_ iso: String?) -> String {
        guard let d = parse(iso) else { return "" }
        return d.formatted(.dateTime.month(.abbreviated).day().year())
    }
    static func weekday(_ iso: String?) -> String {
        guard let d = parse(iso) else { return "" }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

func flag(_ cc: String?) -> String {
    guard let cc, cc.count == 2 else { return "" }
    return cc.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map { String($0) }.joined()
}

enum Deep {
    static func url(_ path: String) -> URL { URL(string: "stamped-app://\(path)")! }
    static let book = url("book"), plan = url("plan"), map = url("map"), add = url("add")
    static func stamp(_ id: String) -> URL { url("stamp/\(id)") }
}

// MARK: - Timeline (shared by every widget)

struct Entry: TimelineEntry {
    let date: Date
    let snap: Snapshot
    var isPreview = false
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), snap: .preview, isPreview: true) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview, Snapshot.load()?.stamps ?? 0 == 0 {
            completion(Entry(date: Date(), snap: .preview, isPreview: true))
        } else {
            completion(Entry(date: Date(), snap: Snapshot.load() ?? .preview, isPreview: Snapshot.load() == nil))
        }
    }

    // One entry per day for a week, so countdowns and "on this day" turn over at midnight.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let snap = Snapshot.load()
        let now = Date(), start = Day.cal.startOfDay(for: now)
        var entries = [Entry(date: now, snap: snap ?? .preview, isPreview: snap == nil)]
        for i in 1...7 { entries.append(Entry(date: Day.add(start, i), snap: snap ?? .preview, isPreview: snap == nil)) }
        completion(Timeline(entries: entries, policy: .after(Day.add(start, 7))))
    }
}
