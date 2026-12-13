import Foundation

struct WeeklyProgress {
    let week: DateInterval
    let target: TimeInterval
    let today: TimeInterval
    let worked: TimeInterval
    var remaining: TimeInterval { max(0, target - worked) }
    var overTarget: TimeInterval { max(0, worked - target) }

    // Display completed minutes throughout so the balance and total add up.
    var balanceText: LocalizedStringResource { balanceText(width: .narrow) }

    func balanceText(width: Duration.UnitsFormatStyle.UnitWidth) -> LocalizedStringResource {
        if remaining > 0 {
            let minutesLeft = ceil(remaining / 60) * 60
            return "\(minutesLeft.clockText(width: width)) left"
        } else if overTarget >= 60 {
            return "\(overTarget.clockText(width: width)) over target"
        }
        return "Target reached"
    }

    init(containing date: Date, entries: [TimeEntry], targetMinutes: Int,
         clock: TimeClockSnapshot? = nil, calendar: Calendar = .current) {
        let week = calendar.dateInterval(of: .weekOfYear, for: date)!
        let day = calendar.dateInterval(of: .day, for: date)!
        self.week = week
        target = TimeInterval(targetMinutes) * 60

        today = entries.worked(during: day, clock: clock, now: date)
        worked = entries.worked(during: week, clock: clock, now: date)
    }
}

extension Array where Element == TimeEntry {
    func worked(during period: DateInterval, clock: TimeClockSnapshot?, now: Date) -> TimeInterval {
        let saved = reduce(0) { $0 + $1.onTheClock(during: period) }
        guard let clock, let start = clock.clockInDate, start < now else { return saved }
        let session = DateInterval(start: start, end: now)
        guard let overlap = session.intersection(with: period) else { return saved }
        return saved + overlap.excluding(clock.legacyBreaks)
    }
}

extension TimeEntry {
    // Include overnight sessions that started before the visible week.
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
