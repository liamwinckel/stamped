import AppIntents

/// "Hey Siri, find trips in Stamped": opens the app on the trips it found in your photos.
@available(iOS 16.0, *)
struct FindTripsIntent: AppIntent {
    static var title: LocalizedStringResource = "Find Trips in My Photos"
    static var description = IntentDescription("Looks through your photos for trips you haven't stamped yet.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PhotoTrips.requestOpen()
        return .result()
    }
}

@available(iOS 16.0, *)
struct StampedShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: FindTripsIntent(), phrases: [
            "Find trips in \(.applicationName)",
            "Find my trips in \(.applicationName)",
            "Find trips with \(.applicationName)",
            "Find unstamped trips in \(.applicationName)"
        ])
    }
}
