import Foundation
import AppIntents

final class TimeKeenShortcuts: AppShortcutsProvider {
    @MainActor private static var dateProvider: DateProvider = RealDateProvider()
    
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ClockIn(),
            phrases: [
                "Clock me in with \(.applicationName)",
                "Start work with \(.applicationName)",
                "Clock in with \(.applicationName)",
                "Start working in \(.applicationName)",
                "Clock in in \(.applicationName)"
            ],
            shortTitle: "Clock In",
            systemImageName: "stopwatch"
        )

        AppShortcut(
            intent: ClockOut(),
            phrases: [
                "Finish work with \(.applicationName)",
                "Clock me out with \(.applicationName)",
                "Clock out with \(.applicationName)",
                "Stop working in \(.applicationName)",
                "Clock out in \(.applicationName)"
            ],
            shortTitle: "Clock Out",
            systemImageName: "stopwatch"
        )
    }
    
    @MainActor static func updateAppShortcutParameters(_ dateProvider: DateProvider) {
        TimeKeenShortcuts.dateProvider = dateProvider
        TimeKeenShortcuts.updateAppShortcutParameters()
    }
}
