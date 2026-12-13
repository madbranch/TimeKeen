import AppIntents
import Foundation
import SwiftData

@MainActor
struct ClockShortcuts {
    let clock: TimeClockManager
    let context: ModelContext
    let settings: UserDefaults
    let dateProvider: DateProvider

    func record(_ action: WorkAction, when: Date?) throws -> (date: Date, confirmation: LocalizedStringResource) {
        let now = dateProvider.now
        let requested = when ?? now
        // A tap can legitimately round forward. Validate the input before rounding.
        guard requested <= now else { throw TimeClockActionError.futureTime }
        _ = try snapshot(at: now)
        defer { clock.refresh(at: now) }
        let date = try clock.perform(action, at: requested).get().effectiveDate
        let today = Calendar.current.isDate(date, inSameDayAs: now)
        let time = date.formatted(date: today ? .omitted : .abbreviated, time: .shortened)
        let confirmation: LocalizedStringResource = switch action {
        case .clockIn: today ? "Clocked in at \(time)" : "Clocked in on \(time)"
        case .clockOut: today ? "Clocked out at \(time)" : "Clocked out on \(time)"
        }
        return (date, confirmation)
    }

    func snapshot(at now: Date) throws -> TimeClockSnapshot {
        clock.refresh(at: now)
        guard clock.snapshot.canClockIn || clock.snapshot.canClockOut else {
            throw TimeClockActionError.unavailable
        }
        return clock.snapshot
    }

    func progress(at now: Date) throws -> WeeklyProgress {
        let snapshot = try snapshot(at: now)
        let calendar = settings.timesheetSchedule.workWeek(in: .current)
        let week = calendar.dateInterval(of: .weekOfYear, for: now)!
        let request = FetchDescriptor<TimeEntry>(predicate: TimeEntry.overlapping(week))
        guard let entries = try? context.fetch(request) else { throw TimeClockActionError.unavailable }
        return WeeklyProgress(containing: now, entries: entries, targetMinutes: settings.weeklyTargetMinutes,
                              clock: snapshot, calendar: calendar)
    }
}

struct ClockStatus: TransientAppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Clock Status")

    @Property(title: "Is Clocked In") var isClockedIn: Bool
    @Property(title: "Start Time") var start: Date?
    @Property(title: "Elapsed Time") var elapsed: Measurement<UnitDuration>

    var displayRepresentation: DisplayRepresentation {
        isClockedIn ? "Clocked in" : "Clocked out"
    }

    init() {}

    init(_ snapshot: TimeClockSnapshot) {
        isClockedIn = snapshot.canClockOut
        start = snapshot.clockInDate
        elapsed = Measurement(value: max(0, snapshot.clockInDuration), unit: .seconds)
    }

    func summary(at now: Date) -> LocalizedStringResource {
        guard let start else { return "You’re clocked out." }
        let time = start.formatted(date: Calendar.current.isDate(start, inSameDayAs: now) ? .omitted : .abbreviated,
                                   time: .shortened)
        if start > now { return "You’re clocked in. Your rounded start time is \(time)." }
        return "You clocked in at \(time). Elapsed time is \(elapsed.value.clockText(width: .wide))."
    }
}

struct WorkProgress: TransientAppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Work Progress")

    @Property(title: "Week Start") var weekStart: Date
    @Property(title: "Today") var today: Measurement<UnitDuration>
    @Property(title: "This week") var worked: Measurement<UnitDuration>
    @Property(title: "Weekly target") var target: Measurement<UnitDuration>
    @Property(title: "Time Remaining") var remaining: Measurement<UnitDuration>
    @Property(title: "Time Over Target") var overTarget: Measurement<UnitDuration>

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(worked.value.clockText) of \(target.value.clockText)")
    }

    init() {}

    init(_ progress: WeeklyProgress) {
        weekStart = progress.week.start
        today = Measurement(value: progress.today, unit: .seconds)
        worked = Measurement(value: progress.worked, unit: .seconds)
        target = Measurement(value: progress.target, unit: .seconds)
        remaining = Measurement(value: progress.remaining, unit: .seconds)
        overTarget = Measurement(value: progress.overTarget, unit: .seconds)
    }
}

struct GetClockStatus: AppIntent {
    static let title: LocalizedStringResource = "Get Clock Status"
    static let description = IntentDescription("Check whether you’re clocked in, when you started and how long you’ve worked.")
    @Dependency var shortcuts: ClockShortcuts

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<ClockStatus> {
        let now = shortcuts.dateProvider.now
        let status = ClockStatus(try shortcuts.snapshot(at: now))
        return .result(value: status, dialog: IntentDialog(status.summary(at: now)))
    }
}

struct GetWorkProgress: AppIntent {
    static let title: LocalizedStringResource = "Get Work Progress"
    static let description = IntentDescription("Check today’s hours and progress toward your weekly target.")
    @Dependency var shortcuts: ClockShortcuts

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<WorkProgress> {
        let progress = try shortcuts.progress(at: shortcuts.dateProvider.now)
        let today = progress.today.clockText(width: .wide)
        let week = progress.worked.clockText(width: .wide)
        let balance = String(localized: progress.balanceText(width: .wide))
        return .result(value: WorkProgress(progress),
                       dialog: "You’ve worked \(today) today and \(week) this week. \(balance).")
    }
}
