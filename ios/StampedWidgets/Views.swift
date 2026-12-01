import SwiftUI
import WidgetKit

// MARK: - Building blocks

/// A stamp picture from the app, turned slightly like it was pressed by hand.
struct StampArt: View {
    let item: Snapshot.StampItem?
    var name: String? = nil
    var tilt: Double = -5
    var theme: Theme

    var body: some View {
        Group {
            if let ui = Snapshot.image(name ?? item?.img) {
                WidgetPicture(ui: ui)
            } else {
                ZStack {
                    Circle().strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 3, dash: [5, 4]))
                    Image(systemName: "seal.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(theme.accent)
                }
                .padding(6)
            }
        }
        .rotationEffect(.degrees(tilt))
        .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
    }
}

/// Stamps and photos stay in full colour even when the Home Screen is tinted or clear (iOS 18 and later).
struct WidgetPicture: View {
    let ui: UIImage
    var fill = false
    var body: some View {
        if #available(iOS 18.0, *) {
            Image(uiImage: ui).resizable().widgetAccentedRenderingMode(.fullColor).aspectRatio(contentMode: fill ? .fill : .fit)
        } else {
            Image(uiImage: ui).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
        }
    }
}

extension View {
    /// Paper-like page background used by the passport widgets.
    func pageBackground(_ theme: Theme) -> some View {
        containerBackground(for: .widget) {
            LinearGradient(colors: [theme.page, theme.page.opacity(0.92)], startPoint: .top, endPoint: .bottom)
        }
    }

    /// The navy cover used by the countdown and world widgets.
    func coverBackground(_ theme: Theme) -> some View {
        containerBackground(for: .widget) {
            ZStack {
                theme.frame
                RadialGradient(colors: [Color.white.opacity(0.14), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
            }
        }
    }
}

struct Eyebrow: View {
    let text: String
    var color: Color
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(1.6)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// Shown until the first stamp exists.
struct EmptyPassport: View {
    let theme: Theme
    var compact = false
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 2.5, dash: [5, 4]))
                Image(systemName: "plus").font(.system(size: 22, weight: .bold)).foregroundStyle(theme.accent)
            }
            .frame(width: compact ? 52 : 64, height: compact ? 52 : 64)
            Text("Your first stamp goes here").font(.system(size: compact ? 13 : 15, weight: .semibold, design: .serif)).multilineTextAlignment(.center).foregroundStyle(theme.ink)
        }
        .widgetURL(Deep.add)
    }
}

// MARK: - Passport: your latest stamps

struct PassportView: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var theme: Theme { Theme(entry.snap.colors) }
    var latest: [Snapshot.StampItem] { entry.snap.latest ?? [] }
    var stats: String {
        let s = entry.snap.stamps ?? latest.count, c = entry.snap.countries ?? 0
        return "\(s) \(s == 1 ? "stamp" : "stamps") · \(c) \(c == 1 ? "country" : "countries")"
    }

    var body: some View {
        Group {
            if latest.isEmpty { EmptyPassport(theme: theme, compact: family == .systemSmall) }
            else {
                switch family {
                case .systemSmall: small
                case .systemMedium: medium
                case .systemLarge: large
                default: extraLarge
                }
            }
        }
        .pageBackground(theme)
    }

    var small: some View {
        let s = latest[0]
        return VStack(spacing: 4) {
            StampArt(item: s, tilt: -6, theme: theme).frame(maxHeight: .infinity)
            Text(s.place).font(.system(size: 14, weight: .bold, design: .serif)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.7)
            Text(Day.short(s.date)).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(theme.muted)
        }
        .widgetURL(Deep.stamp(s.id))
    }

    var medium: some View {
        HStack(spacing: 14) {
            ZStack {
                ForEach(Array(latest.prefix(3).enumerated().reversed()), id: \.element.id) { i, s in
                    StampArt(item: s, tilt: Double(i) * 9 - 6, theme: theme)
                        .frame(width: 96, height: 96)
                        .offset(x: CGFloat(i) * 22 - 20, y: CGFloat(i) * -4)
                }
            }
            .frame(width: 150)
            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(text: entry.snap.book ?? "My passport", color: theme.accent)
                Text(latest[0].place).font(.system(size: 22, weight: .bold, design: .serif)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                Text("\(flag(latest[0].cc)) \(Day.short(latest[0].date))").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.muted)
                Spacer(minLength: 2)
                Text(stats).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.ink.opacity(0.8))
            }
            Spacer(minLength: 0)
        }
        .widgetURL(Deep.stamp(latest[0].id))
    }

    func grid(_ items: [Snapshot.StampItem], columns: Int) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: columns)
        return LazyVGrid(columns: cols, spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, s in
                Link(destination: Deep.stamp(s.id)) {
                    VStack(spacing: 3) {
                        StampArt(item: s, tilt: Double((i * 37) % 13) - 6, theme: theme).frame(height: 78)
                        Text(s.place).font(.system(size: 11, weight: .semibold, design: .serif)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(Day.short(s.date)).font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(theme.muted)
                    }
                }
            }
        }
    }

    var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "Stamped", color: theme.accent)
                Text(entry.snap.book ?? "My Passport").font(.system(size: 20, weight: .bold, design: .serif)).foregroundStyle(theme.ink).lineLimit(1)
            }
            Spacer()
            Text(stats).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.muted)
        }
    }

    var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            grid(Array(latest.prefix(6)), columns: 3)
            Spacer(minLength: 0)
        }
    }

    var extraLarge: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                header
                if let map = Snapshot.image(entry.snap.map) {
                    WidgetPicture(ui: map).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                HStack(spacing: 18) {
                    stat(entry.snap.stamps ?? 0, "stamps")
                    stat(entry.snap.countries ?? 0, "countries")
                    stat(entry.snap.places ?? 0, "places")
                    stat(entry.snap.thisYear ?? 0, "this year")
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, 14)
            Rectangle().fill(theme.ink.opacity(0.1)).frame(width: 1)
            grid(Array(latest.prefix(6)), columns: 3).padding(.leading, 14)
        }
        .widgetURL(Deep.book)
    }

    func stat(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.system(size: 24, weight: .bold, design: .serif)).foregroundStyle(theme.ink)
            Text(label.uppercased()).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(theme.muted)
        }
    }
}

// MARK: - Next trip: the countdown

struct NextTripView: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var theme: Theme { Theme(entry.snap.colors) }

    var trip: Snapshot.Trip? {
        guard let t = entry.snap.next, let d = Day.parse(t.date), Day.between(entry.date, d) >= 0 else { return nil }
        return t
    }
    var daysLeft: Int { trip.flatMap { Day.parse($0.date) }.map { max(0, Day.between(entry.date, $0)) } ?? 0 }
    var progress: Double {
        guard let t = trip, let end = Day.parse(t.date) else { return 0 }
        let start = Day.parse(t.set) ?? Day.add(end, -30)
        let total = max(1, Day.between(start, end))
        return min(1, max(0, 1 - Double(daysLeft) / Double(total)))
    }
    var big: String { daysLeft == 0 ? "Today" : daysLeft == 1 ? "Tomorrow" : "\(daysLeft)" }

    var body: some View {
        Group {
            switch family {
            #if !os(visionOS)
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .accessoryInline: inline
            #endif
            case .systemMedium: medium.coverBackground(theme)
            default: small.coverBackground(theme)
            }
        }
        .widgetURL(Deep.plan)
    }

    // A sun rising over the horizon as the day gets closer.
    func sunrise(_ width: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Circle().fill(theme.accent.opacity(0.25 + progress * 0.6))
                .frame(width: 34 + progress * 20, height: 34 + progress * 20)
                .offset(y: 26 - progress * 22)
            Rectangle().fill(theme.frameInk.opacity(0.5)).frame(height: 1.5)
        }
        .frame(width: width, height: 34)
        .clipped()
    }

    @ViewBuilder var small: some View {
        if let t = trip {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow(text: daysLeft <= 1 ? "You leave" : "Days until", color: theme.accent)
                Text(big).font(.system(size: daysLeft <= 1 ? 30 : 46, weight: .bold, design: .serif)).foregroundStyle(theme.frameInk)
                    .minimumScaleFactor(0.6).lineLimit(1).contentTransition(.numericText())
                Text("\(flag(t.cc)) \(t.place)").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.frameInk).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                sunrise(140).frame(maxWidth: .infinity)
            }
        } else { noTrip }
    }

    @ViewBuilder var medium: some View {
        if let t = trip {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: t.trip?.isEmpty == false ? t.trip! : "Next trip", color: theme.accent)
                    Text(big).font(.system(size: 50, weight: .bold, design: .serif)).foregroundStyle(theme.frameInk).lineLimit(1).minimumScaleFactor(0.6)
                    Text(daysLeft <= 1 ? "you leave for \(t.place)" : "days until \(t.place)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.frameInk.opacity(0.85)).lineLimit(2)
                    Spacer(minLength: 2)
                    Text(Day.weekday(t.date)).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(theme.frameInk.opacity(0.65))
                }
                Spacer(minLength: 0)
                VStack {
                    StampArt(item: nil, name: t.img, tilt: 6, theme: theme).frame(width: 104, height: 104)
                    ProgressView(value: progress).tint(theme.accent).frame(width: 100)
                }
            }
        } else { noTrip }
    }

    var noTrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "airplane.departure").font(.system(size: 22, weight: .semibold)).foregroundStyle(theme.accent)
            Text("Where to next?").font(.system(size: 17, weight: .bold, design: .serif)).foregroundStyle(theme.frameInk)
            if let w = entry.snap.bucket?.first {
                Text("Maybe \(flag(w.cc)) \(w.place)?").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.frameInk.opacity(0.75)).lineLimit(2)
            } else {
                Text("Plan a trip and count down to it").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.frameInk.opacity(0.75)).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    #if !os(visionOS)
    @ViewBuilder var circular: some View {
        if trip != nil {
            Gauge(value: progress) {
                Image(systemName: "airplane")
            } currentValueLabel: {
                Text(daysLeft <= 1 ? (daysLeft == 0 ? "Go" : "1") : "\(daysLeft)").font(.system(size: 18, weight: .bold, design: .rounded))
            }
            .gaugeStyle(.accessoryCircular)
            .containerBackground(for: .widget) { Color.clear }
        } else {
            ZStack { AccessoryWidgetBackground(); Image(systemName: "airplane.departure").font(.title3) }
                .containerBackground(for: .widget) { Color.clear }
        }
    }

    var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let t = trip {
                Label(t.place, systemImage: "airplane").font(.headline).lineLimit(1).widgetAccentable()
                Text(daysLeft == 0 ? "Today" : daysLeft == 1 ? "Tomorrow" : "\(daysLeft) days").font(.system(.body, design: .rounded).weight(.semibold))
                Text(Day.weekday(t.date)).font(.caption).foregroundStyle(.secondary)
            } else {
                Label("Where to next?", systemImage: "airplane.departure").font(.headline).widgetAccentable()
                Text("Plan a trip in Stamped").font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color.clear }
    }

    var inline: some View {
        Group {
            if let t = trip {
                Label(daysLeft == 0 ? "\(t.place) today" : daysLeft == 1 ? "\(t.place) tomorrow" : "\(daysLeft) days to \(t.place)", systemImage: "airplane")
            } else {
                Label("Plan your next trip", systemImage: "airplane.departure")
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }
    #endif
}

// MARK: - World: countries you've been to

struct WorldView: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var theme: Theme { Theme(entry.snap.colors) }
    var countries: Int { entry.snap.countries ?? 0 }
    var share: Double { min(1, Double(countries) / 195) }

    var body: some View {
        Group {
            switch family {
            #if !os(visionOS)
            case .accessoryCircular:
                Gauge(value: share) { Image(systemName: "globe.americas.fill") } currentValueLabel: { Text("\(countries)").font(.system(size: 18, weight: .bold, design: .rounded)) }
                    .gaugeStyle(.accessoryCircular)
                    .containerBackground(for: .widget) { Color.clear }
            #endif
            case .systemMedium: medium.coverBackground(theme)
            case .systemLarge: large.coverBackground(theme)
            default: small.coverBackground(theme)
            }
        }
        .widgetURL(Deep.map)
    }

    var ring: some View {
        ZStack {
            Circle().stroke(theme.frameInk.opacity(0.15), lineWidth: 9)
            Circle().trim(from: 0, to: max(0.02, share)).stroke(theme.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
            VStack(spacing: -2) {
                Text("\(countries)").font(.system(size: 30, weight: .bold, design: .serif)).foregroundStyle(theme.frameInk)
                Text("of 195").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(theme.frameInk.opacity(0.7))
            }
        }
    }

    var small: some View {
        VStack(spacing: 8) {
            ring.frame(width: 92, height: 92)
            Text(countries == 1 ? "country visited" : "countries visited").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.frameInk.opacity(0.85))
        }
    }

    @ViewBuilder var map: some View {
        if let img = Snapshot.image(entry.snap.map) {
            WidgetPicture(ui: img).clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            Image(systemName: "globe.europe.africa.fill").resizable().scaledToFit().foregroundStyle(theme.accent.opacity(0.8)).padding(10)
        }
    }

    var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "Your world", color: theme.accent)
                Text("\(countries)").font(.system(size: 44, weight: .bold, design: .serif)).foregroundStyle(theme.frameInk)
                Text(countries == 1 ? "country" : "countries").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.frameInk.opacity(0.85))
                Spacer(minLength: 0)
                Text("\(Int((share * 100).rounded()))% of the world").font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(theme.frameInk.opacity(0.65))
            }
            map
        }
    }

    var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(text: "Your world", color: theme.accent)
                Spacer()
                if let since = entry.snap.since { Text("Since \(String(since))").font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(theme.frameInk.opacity(0.65)) }
            }
            map
            HStack {
                tile(entry.snap.countries ?? 0, "countries")
                tile(entry.snap.places ?? 0, "places")
                tile(entry.snap.stamps ?? 0, "stamps")
                tile(entry.snap.thisYear ?? 0, "this year")
            }
            Text((entry.snap.latest ?? []).compactMap { flag($0.cc) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.prefix(10).joined(separator: " "))
                .font(.system(size: 20)).lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    func tile(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text("\(n)").font(.system(size: 22, weight: .bold, design: .serif)).foregroundStyle(theme.frameInk)
            Text(label.uppercased()).font(.system(size: 8.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.frameInk.opacity(0.65)).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - On this day: a memory

struct MemoryView: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var theme: Theme { Theme(entry.snap.colors) }

    /// The stamp from this date in an earlier year, or the closest one; otherwise a throwback that changes daily.
    var memory: Snapshot.StampItem? {
        let list = entry.snap.memories ?? []
        guard !list.isEmpty else { return nil }
        let today = Day.cal.dateComponents([.year, .month, .day], from: entry.date)
        func gap(_ s: Snapshot.StampItem) -> Int {
            guard let d = Day.parse(s.date) else { return 999 }
            let c = Day.cal.dateComponents([.year, .month, .day], from: d)
            guard (c.year ?? 0) < (today.year ?? 0) else { return 999 }
            let thisYear = Day.cal.date(from: DateComponents(year: today.year, month: c.month, day: c.day)) ?? entry.date
            return abs(Day.between(entry.date, thisYear))
        }
        if let best = list.min(by: { gap($0) < gap($1) }), gap(best) <= 3 { return best }
        let n = Day.between(Date(timeIntervalSince1970: 0), entry.date)
        let withPhotos = list.filter { $0.photo != nil }
        let pool = withPhotos.isEmpty ? list : withPhotos
        return pool[abs(n) % pool.count]
    }
    func caption(_ s: Snapshot.StampItem) -> String {
        guard let d = Day.parse(s.date) else { return "" }
        let years = Day.cal.dateComponents([.year], from: d, to: entry.date).year ?? 0
        let sameDay = Day.cal.component(.month, from: d) == Day.cal.component(.month, from: entry.date) && Day.cal.component(.day, from: d) == Day.cal.component(.day, from: entry.date)
        if sameDay { return years == 1 ? "One year ago today" : "\(years) years ago today" }
        return years <= 0 ? "Earlier this year" : years == 1 ? "A year ago" : "\(years) years ago"
    }

    var body: some View {
        Group {
            if let m = memory {
                if let photo = Snapshot.image(m.photo) { photoCard(m, photo) } else { stampCard(m) }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath").font(.title2).foregroundStyle(theme.accent)
                    Text("Your memories will show up here").font(.system(size: 13, weight: .semibold, design: .serif)).multilineTextAlignment(.center).foregroundStyle(theme.ink)
                }
                .padding(16)
                .pageBackground(theme)
            }
        }
    }

    func photoCard(_ m: Snapshot.StampItem, _ photo: UIImage) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(caption(m).uppercased()).font(.system(size: 9.5, weight: .semibold, design: .monospaced)).tracking(1.2).foregroundStyle(.white.opacity(0.85))
                    Text("\(flag(m.cc)) \(m.place)").font(.system(size: family == .systemSmall ? 16 : 20, weight: .bold, design: .serif)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    if family != .systemSmall { Text(Day.short(m.date)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.8)) }
                }
                Spacer(minLength: 4)
                if family != .systemSmall { StampArt(item: m, tilt: 8, theme: theme).frame(width: family == .systemLarge ? 92 : 64, height: family == .systemLarge ? 92 : 64) }
            }
            .padding(14)
        }
        .containerBackground(for: .widget) {
            WidgetPicture(ui: photo, fill: true)
        }
        .widgetURL(Deep.stamp(m.id))
    }

    func stampCard(_ m: Snapshot.StampItem) -> some View {
        Group {
            if family == .systemSmall {
                VStack(spacing: 4) {
                    Eyebrow(text: caption(m), color: theme.accent)
                    StampArt(item: m, tilt: 5, theme: theme).frame(maxHeight: .infinity)
                    Text(m.place).font(.system(size: 14, weight: .bold, design: .serif)).foregroundStyle(theme.ink).lineLimit(1)
                }
            } else {
                HStack(spacing: 14) {
                    StampArt(item: m, tilt: 5, theme: theme).frame(width: family == .systemLarge ? 160 : 110)
                    VStack(alignment: .leading, spacing: 4) {
                        Eyebrow(text: caption(m), color: theme.accent)
                        Text("You were in").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.muted)
                        Text("\(flag(m.cc)) \(m.place)").font(.system(size: 22, weight: .bold, design: .serif)).foregroundStyle(theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                        Text(Day.short(m.date)).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(16)
        .pageBackground(theme)
        .widgetURL(Deep.stamp(m.id))
    }
}
