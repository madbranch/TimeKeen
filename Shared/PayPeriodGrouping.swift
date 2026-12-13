import Foundation

struct DayGroup: Identifiable {
    let id: Date
    let entries: [TimeEntry]
}

extension Array where Element == TimeEntry {
    func groupByDay(including runningStart: Date? = nil, calendar: Calendar = .current) -> [DayGroup] {
        var groups = Dictionary(grouping: self) { calendar.startOfDay(for: $0.start) }
        if let runningStart {
            let day = calendar.startOfDay(for: runningStart)
            if groups[day] == nil { groups[day] = [] }
        }
        return groups.map { DayGroup(id: $0.key, entries: $0.value) }.sorted { $0.id > $1.id }
    }

    func group(by schedule: TimesheetSchedule, calendar: Calendar = .current) -> [PayPeriod] {
        // A session spanning the boundary contributes to both sheets, even when
        // no other session starts in the second one. Keep a single editable record.
        var groups = [ClosedRange<Date>: [TimeEntry]]()
        guard let first else { return [] }
        var current = schedule.range(containing: first.start, calendar: calendar)
        for entry in self {
            if !current.contains(entry.start) {
                current = schedule.range(containing: entry.start, calendar: calendar)
            }
            var range = current
            groups[range, default: []].append(entry)
            while entry.end > range.timesheetInterval.end {
                range = schedule.range(containing: range.timesheetInterval.end, calendar: calendar)
                groups[range, default: []].append(entry)
            }
        }
        return groups.map { PayPeriod(range: $0.key, timeEntries: $0.value) }
            .sorted { $0.range.lowerBound > $1.range.lowerBound }
    }
}

struct TimesheetWeek {
    struct Day: Identifiable {
        let id: Date
        let worked: TimeInterval
    }

    let days: [Day]
    let sessions: [DayGroup]
    let runningStart: Date?
    var total: TimeInterval { days.reduce(0) { $0 + $1.worked } }

    var hasRoundingDifference: Bool {
        days.reduce(0) { $0 + $1.worked.timesheetHundredths } != total.timesheetHundredths
    }

    // A monthly or twice-monthly sheet can start or end partway through a work week.
    static func ranges(in timesheet: ClosedRange<Date>, calendar: Calendar) -> [ClosedRange<Date>] {
        var ranges = [ClosedRange<Date>]()
        var start = timesheet.lowerBound
        while start <= timesheet.upperBound {
            let next = calendar.dateInterval(of: .weekOfYear, for: start)!.end
            ranges.append(start...min(next - 1, timesheet.upperBound))
            start = next
        }
        return ranges
    }

    init(range: ClosedRange<Date>, entries: [TimeEntry], clock: TimeClockSnapshot?,
         now: Date, calendar: Calendar) {
        // Each session stays editable as one record even when its hours span two days.
        let interval = range.timesheetInterval
        let entries = entries.filter { $0.start < interval.end && $0.end > interval.start }
        runningStart = clock?.clockInDate.flatMap { start in
            start < interval.end && now >= interval.start ? start : nil
        }
        sessions = entries.groupByDay(including: runningStart, calendar: calendar)

        var days = [Day]()
        var date = range.lowerBound
        while date <= range.upperBound {
            let day = calendar.dateInterval(of: .day, for: date)!
            let worked = entries.worked(during: day, clock: clock, now: now)
            days.append(Day(id: day.start, worked: worked))
            date = day.end
        }
        self.days = days
    }
}

extension TimeInterval {
    // Use the same completed minutes as the clock. Round only for decimal display.
    var timesheetHundredths: Int {
        let minutes = Int(self / 60)
        return Int((Double(minutes) * 100 / 60).rounded())
    }
}
