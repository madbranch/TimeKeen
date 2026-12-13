import Foundation
import AppIntents

struct ClockOut: AppIntent {
    static let title: LocalizedStringResource = "Clock Out"
    static let description = IntentDescription("Clock out and stop working.")

    @Parameter(title: "When", description: "When to clock out.")
    var when: Date?
    @Dependency var shortcuts: ClockShortcuts

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Date> {
        let recording = try shortcuts.record(.clockOut, when: when)
        return .result(value: recording.date, dialog: IntentDialog(recording.confirmation))
    }
}
