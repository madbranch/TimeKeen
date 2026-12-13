import Foundation
import AppIntents

struct ClockIn: AppIntent {
    static let title: LocalizedStringResource = "Clock In"
    static let description = IntentDescription("Clock in and start working.")

    @Parameter(title: "When", description: "When to clock in.")
    var when: Date?
    @Dependency var shortcuts: ClockShortcuts

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Date> {
        let recording = try shortcuts.record(.clockIn, when: when)
        return .result(value: recording.date, dialog: IntentDialog(recording.confirmation))
    }
}
