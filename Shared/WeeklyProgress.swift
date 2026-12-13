import Foundation

struct WeeklyProgress {
    let week: DateInterval
    let target: TimeInterval
    let today: TimeInterval
    let worked: TimeInterval
    var remaining: TimeInterval { max(0, target - worked) }
    var overTarget: TimeInterval { max(0, worked - target) }

    init(containing date: Date, entries: [TimeEntry], targetMinutes: Int,
         clock: TimeClockSnapshot? = nil, calendar: Calendar = .current) {
        let week = calendar.dateInterval(of: .weekOfYear, for: date)!
        let day = calendar.dateInterval(of: .day, for: date)!
        self.week = week
        target = TimeInterval(targetMinutes) * 60

        func total(during period: DateInterval) -> TimeInterval {
            let saved = entries.reduce(0) { $0 + $1.onTheClock(during: period) }
            guard let clock, let start = clock.clockInDate, start < date else { return saved }
            let session = DateInterval(start: start, end: date)
            guard let overlap = session.intersection(with: period) else { return saved }
            return saved + overlap.excluding(clock.legacyBreaks)
        }

        today = total(during: day)
        worked = total(during: week)
    }
}

extension TimeEntry {
    // Unlike a timesheet grouped by start date, progress includes overnight
    // sessions that started before the visible week.
    static func overlapping(_ period: DateInterval) -> Predicate<TimeEntry> {
        let start = period.start
        let end = period.end
        return #Predicate { $0.start < end && $0.end > start }
    }

    func onTheClock(during period: DateInterval) -> TimeInterval {
        let from = max(start, period.start)
        let to = min(end, period.end)
        guard from < to else { return 0 }
        if from == start && to == end { return onTheClock }

        return DateInterval(start: from, end: to).excluding(breaks.map(\.dateInterval))
    }
}

private extension DateInterval {
    // Deduct only the portion of each legacy break on this side of midnight.
    func excluding(_ breaks: [DateInterval]) -> TimeInterval {
        breaks.reduce(duration) { worked, pause in
            worked - (intersection(with: pause)?.duration ?? 0)
        }
    }
}
