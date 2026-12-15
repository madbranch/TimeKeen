import Foundation

extension Calendar {
    func dateOnly(from date: Date) -> Date? {
        return self.date(from: self.dateComponents([.year, .month, .day], from: date))
    }

    func getRoundedDate(minuteInterval: Int, from date: Date) -> Date {
        guard minuteInterval > 0, let minute = dateInterval(of: .minute, for: date) else { return date }
        // Measure from the previous interval boundary so seconds count
        // toward the midpoint, including for one-minute rounding.
        let remainder = component(.minute, from: date) % minuteInterval
        let lower = minute.start.addingTimeInterval(-TimeInterval(remainder * 60))
        let interval = TimeInterval(minuteInterval) * 60
        return date.timeIntervalSince(lower) < interval / 2 ? lower : lower.addingTimeInterval(interval)
    }

    // Even a brief session counts for one interval if both taps round to the same time.
    func roundedClockOut(at date: Date, start: Date, minuteInterval: Int) -> Date {
        let end = getRoundedDate(minuteInterval: minuteInterval, from: date)
        return end == start ? start.addingTimeInterval(TimeInterval(minuteInterval) * 60) : end
    }
}

extension DateInterval {
    // Deduct only the portion of each legacy break on this side of midnight.
    func excluding(_ breaks: [DateInterval]) -> TimeInterval {
        breaks.reduce(duration) { worked, pause in
            worked - (intersection(with: pause)?.duration ?? 0)
        }
    }
}

// Freeze the suggestion and the session it belongs to while the picker is open.
struct ClockTimeChoice: Identifiable {
    let id = UUID()
    let revision: UUID?
    let start: Date?
    let minuteInterval: Int
    let earliestEnd: Date?
    let suggested: Date

    init(now: Date, start: Date?, revision: UUID?, minuteInterval: Int, calendar: Calendar = .current) {
        self.revision = revision
        self.start = start
        self.minuteInterval = minuteInterval
        let rounded = calendar.getRoundedDate(minuteInterval: minuteInterval, from: now)
        // A future start or a change in rounding can put "now" before the
        // first selectable end. Never offer a time the clock would change.
        if let start {
            let boundary = calendar.getRoundedDate(minuteInterval: minuteInterval, from: start)
            let first = boundary > start ? boundary : boundary + TimeInterval(minuteInterval * 60)
            earliestEnd = first
            suggested = max(rounded, first)
        } else {
            earliestEnd = nil
            suggested = rounded
        }
    }
}
