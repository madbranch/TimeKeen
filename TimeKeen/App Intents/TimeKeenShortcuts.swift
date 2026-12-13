import Foundation
import AppIntents

final class TimeKeenShortcuts: AppShortcutsProvider {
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

        AppShortcut(
            intent: GetClockStatus(),
            phrases: [
                "Am I clocked in with \(.applicationName)",
                "When did I clock in with \(.applicationName)",
                "Check my clock status with \(.applicationName)"
            ],
            shortTitle: "Get Clock Status",
            systemImageName: "clock"
        )

        AppShortcut(
            intent: GetWorkProgress(),
            phrases: [
                "How much have I worked with \(.applicationName)",
                "Check my hours with \(.applicationName)",
                "How much time do I have left this week with \(.applicationName)"
            ],
            shortTitle: "Get Work Progress",
            systemImageName: "chart.bar"
        )
    }
}
