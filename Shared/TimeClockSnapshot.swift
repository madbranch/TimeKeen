import Foundation
import SwiftData

struct TimeClockSnapshot: Equatable {
    let clockInState: ClockInState
    let clockInDate: Date?
    let clockInDuration: TimeInterval
    let sinceClockIn: TimeInterval
    let canClockIn: Bool
    let canClockOut: Bool
    // A running session from an older app version may span a day or week boundary.
    var legacyBreaks: [DateInterval] = []
    var lastClockOutID: PersistentIdentifier?
    var revision: UUID?
    var lastTap: Date?

    static let unavailable = TimeClockSnapshot(
        clockInState: .clockedOut,
        clockInDate: nil,
        clockInDuration: .zero,
        sinceClockIn: .zero,
        canClockIn: false,
        canClockOut: false
    )
}

