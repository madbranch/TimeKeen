import Foundation

struct WeeklyProgress {
    let week: DateInterval
    let target: TimeInterval
    let worked: TimeInterval
    var remaining: TimeInterval { max(0, target - worked) }
    var overTarget: TimeInterval { max(0, worked - target) }

    init(containing date: Date, entries: [TimeEntry], targetMinutes: Int, calendar: Calendar = .current) {
        let week = calendar.dateInterval(of: .weekOfYear, for: date)!
        self.week = week
        target = TimeInterval(targetMinutes) * 60
        worked = entries.reduce(0) { $0 + $1.onTheClock(during: week) }
    }
}

extension TimeEntry {
    func onTheClock(during period: DateInterval) -> TimeInterval {
        let from = max(start, period.start)
        let to = min(end, period.end)
        guard from < to else { return 0 }
        if from == start && to == end { return onTheClock }

        // For a session spanning midnight, deduct only the part of each legacy
        // break that falls on this side of the boundary.
        let deducted = breaks.reduce(0.0) { total, pause in
            total + max(0, min(to, pause.end).timeIntervalSince(max(from, pause.start)))
        }
        return to.timeIntervalSince(from) - deducted
    }
}
