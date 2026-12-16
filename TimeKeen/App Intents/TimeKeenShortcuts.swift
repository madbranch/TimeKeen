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
                "Clock in in \(.applicationName)",
                "Punch me in with \(.applicationName)",
                "Punch in with \(.applicationName)",
                "Start my shift with \(.applicationName)",
                "Start my workday with \(.applicationName)",
                "I'm starting work with \(.applicationName)",
                "I'm back at work with \(.applicationName)",
                "Resume work with \(.applicationName)",
                "Start tracking my time with \(.applicationName)",
                "Clock me in using \(.applicationName)",
                "Start work in \(.applicationName)"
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
                "Clock out in \(.applicationName)",
                "Punch me out with \(.applicationName)",
                "Punch out with \(.applicationName)",
                "End my shift with \(.applicationName)",
                "End my workday with \(.applicationName)",
                "I'm done working with \(.applicationName)",
                "I'm finished work with \(.applicationName)",
                "I'm stopping work with \(.applicationName)",
                "Stop tracking my time with \(.applicationName)",
                "Clock me out using \(.applicationName)",
                "Finish work in \(.applicationName)"
            ],
            shortTitle: "Clock Out",
            systemImageName: "stopwatch"
        )

        AppShortcut(
            intent: GetClockStatus(),
            phrases: [
                "Am I clocked in with \(.applicationName)",
                "When did I clock in with \(.applicationName)",
                "Check my clock status with \(.applicationName)",
                "Am I still clocked in with \(.applicationName)",
                "Did I clock in with \(.applicationName)",
                "Did I clock out with \(.applicationName)",
                "What time did I start work with \(.applicationName)",
                "How long have I been clocked in with \(.applicationName)",
                "Am I on the clock with \(.applicationName)",
                "When did I start working with \(.applicationName)",
                "Check my clock status in \(.applicationName)",
                "Check my clock status using \(.applicationName)"
            ],
            shortTitle: "Get Clock Status",
            systemImageName: "clock"
        )

        AppShortcut(
            intent: GetWorkProgress(),
            phrases: [
                "How much have I worked with \(.applicationName)",
                "Check my hours with \(.applicationName)",
                "How much time do I have left this week with \(.applicationName)",
                "How many hours have I worked today with \(.applicationName)",
                "How many hours have I worked this week with \(.applicationName)",
                "How many hours do I have left with \(.applicationName)",
                "How much longer do I need to work this week with \(.applicationName)",
                "What's my weekly total with \(.applicationName)",
                "How am I doing this week with \(.applicationName)",
                "Have I reached my weekly goal with \(.applicationName)",
                "Show my hours with \(.applicationName)",
                "Check my hours in \(.applicationName)",
                "Check my hours using \(.applicationName)"
            ],
            shortTitle: "Get Work Progress",
            systemImageName: "chart.bar"
        )
    }
}
