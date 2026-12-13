import AppIntents
import Foundation
import WidgetKit

struct ClockControlValue: Equatable, Sendable {
    static let kind = "com.timekeen.TimeKeen.ClockControl"
    let action: WorkAction
    let revision: String

    init(snapshot: TimeClockSnapshot) throws {
        guard snapshot.canClockIn || snapshot.canClockOut else { throw TimeClockActionError.unavailable }
        action = snapshot.canClockIn ? .clockIn : .clockOut
        // An upgraded clock may not yet have a revision. Its first tap assigns one.
        revision = snapshot.revision?.uuidString ?? "initial"
    }

    static let preview = ClockControlValue(action: .clockIn, revision: "preview")

    init(action: WorkAction, revision: String) {
        self.action = action
        self.revision = revision
    }
}

// On iOS 26 this protocol routes the tap to the app's clock manager, so the
// extension never becomes a second writer. No Live Activity is started.
struct ClockControlIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Time Clock"
    static let isDiscoverable = false
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Work Action") var action: WorkAction
    @Parameter(title: "Clock Revision") var revision: String
    @Dependency var clock: TimeClockManager

    init() {}

    init(_ value: ClockControlValue) {
        action = value.action
        revision = value.revision
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        do {
            try clock.performControl(ClockControlValue(action: action, revision: revision), at: .now)
        } catch {
            ControlCenter.shared.reloadControls(ofKind: ClockControlValue.kind)
            throw error
        }
        return .result()
    }
}
