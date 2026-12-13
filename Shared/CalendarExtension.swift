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
}
