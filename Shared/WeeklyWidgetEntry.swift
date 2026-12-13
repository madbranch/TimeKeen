import Foundation
import SwiftData
import WidgetKit

struct WeeklyWidgetEntry: TimelineEntry {
    static let kind = "TimeKeenWidgetExtension"

    let date: Date
    let progress: WeeklyProgress?
    let sessionStart: Date?

    // Anchor the live counter to this week's hours, even if the session
    // began last week or includes time deducted by an earlier app version.
    var weekTimerStart: Date? {
        guard let progress, let sessionStart, sessionStart <= date else { return nil }
        return date - progress.worked
    }

    static func timeline(at now: Date, container: ModelContainer, defaults: UserDefaults?) throws -> [Self] {
        guard let defaults else { throw TimeClockActionError.unavailable }
        let clock = TimeClockActionService(userDefaults: defaults).loadSnapshot(now: now)
        guard clock.canClockIn || clock.canClockOut else { throw TimeClockActionError.unavailable }

        let calendar = defaults.timesheetSchedule.workWeek(in: .current)
        let week = calendar.dateInterval(of: .weekOfYear, for: now)!
        let nextWeek = calendar.dateInterval(of: .weekOfYear, for: week.end)!
        let period = DateInterval(start: week.start, end: nextWeek.end)
        let context = ModelContext(container)
        let entries = try context.fetch(FetchDescriptor(predicate: TimeEntry.overlapping(period)))
        let target = defaults.weeklyTargetMinutes
        let sessionStart = clock.clockInDate.map { _ in now - clock.clockInDuration }

        // Supply the rollover in advance. WidgetKit can defer a reload past midnight.
        var dates = [now, week.end]
        if let sessionStart, now < sessionStart && sessionStart < week.end {
            dates.insert(sessionStart, at: 1)
        }
        return dates.map { date in
            let progress = WeeklyProgress(containing: date, entries: entries, targetMinutes: target,
                                          clock: clock, calendar: calendar)
            return Self(date: date, progress: progress, sessionStart: sessionStart)
        }
    }
}
