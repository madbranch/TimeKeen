import Foundation
import SwiftData
import SwiftUI
import WidgetKit

/// The clock and timesheet share one snapshot and one guard against double taps.
@MainActor
@Observable
final class TimeClockManager {
    private let service: TimeClockActionService
    private let reloadControl: () -> Void
    private var lastTap: ContinuousClock.Instant?
    @ObservationIgnored var didChange: (() -> Void)?
    private(set) var snapshot: TimeClockSnapshot
    var error: TimeClockActionError?

    init(service: TimeClockActionService, reloadControl: @escaping () -> Void = {}) {
        self.service = service
        self.reloadControl = reloadControl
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
                WidgetCenter.shared.reloadTimelines(ofKind: WeeklyWidgetEntry.kind)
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

        switch perform(action, at: date) {
        case .success:
            lastTap = tap
            error = nil
        case let .failure(failure):
            error = failure
        }
    }

    // Revalidate the exact action and transition shown by the system. A newer
    // session can have the same state and even the same rounded start.
    func performControl(_ displayed: ClockControlValue, at now: Date, tap: ContinuousClock.Instant = .now) throws {
        refresh(at: now)
        guard try ClockControlValue(snapshot: snapshot) == displayed else {
            throw TimeClockActionError.staleControl
        }
        if let lastTap, tap - lastTap < .milliseconds(600) { throw TimeClockActionError.staleControl }
        if let previous = snapshot.lastTap, now >= previous, now.timeIntervalSince(previous) < 0.6 {
            throw TimeClockActionError.staleControl
        }
        // WidgetKit reloads the control after its intent finishes. Reloading it
        // earlier can show the next action while taps are still being ignored.
        _ = try apply(displayed.action, at: now).get()
        lastTap = tap
    }

    // Watch requests and shortcuts specify an action, independent of local button taps.
    func perform(_ action: WorkAction, at date: Date) -> Result<TimeClockMutationResult, TimeClockActionError> {
        let result = apply(action, at: date)
        if case .success = result { reloadControl() }
        return result
    }

    private func apply(_ action: WorkAction, at date: Date) -> Result<TimeClockMutationResult, TimeClockActionError> {
        let result = switch action {
        case .clockIn: service.clockIn(at: date)
        case .clockOut: service.clockOut(at: date)
        }
        switch result {
        case .success(let mutation):
            snapshot = mutation.snapshot
            didChange?()
        case .failure:
            refresh(at: date)
        }
        return result
    }

    func editStart(from original: Date, to date: Date, now: Date) throws {
        let result = service.editStart(from: original, to: date, now: now)
        refresh(at: now)
        try result.get()
        didChange?()
    }

    func editEnd(of entry: TimeEntry, from original: Date, to date: Date) throws {
        try service.editEnd(of: entry, from: original, to: date)
        didChange?()
    }

    func timesheetDidChange() {
        service.reloadWidgets()
        didChange?()
    }

    func saveTimesheetChanges(in context: ModelContext) {
        do {
            // The widget reads through its own context and cannot see pending edits.
            try context.save()
            timesheetDidChange()
        } catch {
            self.error = .correctionFailed
        }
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
