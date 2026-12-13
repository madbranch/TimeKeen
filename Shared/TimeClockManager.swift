import Foundation
import SwiftData
import SwiftUI
import WidgetKit

/// The clock and timesheet share one snapshot and one guard against double taps.
@MainActor
@Observable
final class TimeClockManager {
    private let service: TimeClockActionService
    private var lastTap: ContinuousClock.Instant?
    private(set) var snapshot: TimeClockSnapshot
    var error: TimeClockActionError?

    init(service: TimeClockActionService) {
        self.service = service
        snapshot = service.loadSnapshot(now: .now)
    }

    static func actionService(context: ModelContext) -> TimeClockActionService {
        TimeClockActionService(
            persistClockOut: { entry in
                try context.transaction {
                    context.insert(entry)
                }
            },
            reloadWidgets: {
                WidgetCenter.shared.reloadTimelines(ofKind: "TimeKeenWidgetExtension")
            }
        )
    }

    var clockInDuration: TimeInterval { max(0, snapshot.clockInDuration) }

    func refresh(at date: Date) {
        snapshot = service.loadSnapshot(now: date)
    }

    func handle(_ action: WorkAction, at date: Date, tap: ContinuousClock.Instant = .now) {
        // Measure taps independently of the selected time and the rounding interval.
        if let lastTap, tap - lastTap < .milliseconds(600) { return }

        let result = switch action {
        case .clockIn: service.clockIn(at: date)
        case .clockOut: service.clockOut(at: date)
        }
        switch result {
        case let .success(mutation):
            snapshot = mutation.snapshot
            lastTap = tap
            error = nil
        case let .failure(failure):
            error = failure
            refresh(at: date)
        }
    }

    func editStart(from original: Date, to date: Date, now: Date) throws {
        defer { refresh(at: now) }
        try service.editStart(from: original, to: date, now: now).get()
    }

    func editEnd(of entry: TimeEntry, from original: Date, to date: Date) throws {
        try service.editEnd(of: entry, from: original, to: date)
    }
}

extension View {
    func clockErrorAlert(_ manager: TimeClockManager) -> some View {
        alert("Clock Error", isPresented: Binding(
            get: { manager.error != nil },
            set: { if !$0 { manager.error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(manager.error?.localizedDescription ?? "")
        }
    }
}
