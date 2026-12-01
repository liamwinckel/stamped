import SwiftUI
import WidgetKit

/// Lock Screen and StandBy sizes exist on iPhone and iPad; Apple Vision Pro has Home-style sizes only.
enum Families {
    #if os(visionOS)
    static let trip: [WidgetFamily] = [.systemSmall, .systemMedium]
    static let world: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
    #else
    static let trip: [WidgetFamily] = [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]
    static let world: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular]
    #endif
}

@main
struct StampedWidgets: WidgetBundle {
    var body: some Widget {
        PassportWidget()
        NextTripWidget()
        WorldWidget()
        MemoryWidget()
    }
}

/// Your latest stamps: one big stamp, a fanned handful, a passport page, or (iPad and Mac) an open spread.
struct PassportWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Passport", provider: Provider()) { PassportView(entry: $0) }
            .configurationDisplayName("Passport")
            .description("Your latest stamps, right on your Home Screen.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

/// The countdown to your next trip, with a sun that rises as the day gets closer. Also on the Lock Screen.
struct NextTripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextTrip", provider: Provider()) { NextTripView(entry: $0) }
            .configurationDisplayName("Next Trip")
            .description("Count down the days to your next trip.")
            .supportedFamilies(Families.trip)
    }
}

/// How much of the world you've seen: a ring, or your map with the countries you've been to in gold.
struct WorldWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "World", provider: Provider()) { WorldView(entry: $0) }
            .configurationDisplayName("Your World")
            .description("Countries you've been to, with your map.")
            .supportedFamilies(Families.world)
    }
}

/// A memory each day: where you were on this date, with your photo when there is one.
struct MemoryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Memory", provider: Provider()) { MemoryView(entry: $0) }
            .configurationDisplayName("On This Day")
            .description("Where you were on this day, with your photo.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
