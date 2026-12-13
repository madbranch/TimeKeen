import Foundation

extension Calendar {
    func dateOnly(from date: Date) -> Date? {
        return self.date(from: self.dateComponents([.year, .month, .day], from: date))
    }
    func previousDay(from date: Date) -> Date? {
        return self.date(byAdding: .day, value: -1, to: date)
    }
    
    func nextDay(from date: Date) -> Date? {
        return self.date(byAdding: .day, value: 1, to: date)
    }
    
    func endOfDay(from date: Date) -> Date? {
        guard let nextDay = self.nextDay(from: date) else {
            return nil
        }
        
        return self.date(byAdding: .second, value: -1, to: nextDay)
    }
    
    func previousMonth(from date: Date) -> Date? {
        return self.date(byAdding: .month, value: -1, to: date)
    }
    
    func nextMonth(from date: Date) -> Date? {
        return self.date(byAdding: .month, value: 1, to: date)
    }
    
    func startMonth(from date: Date) -> Date? {
        return self.date(from: self.dateComponents([.year, .month], from: date))
    }
    
    func endMonth(from date: Date) -> Date? {
        return self.previousDay(from: self.startMonth(from: self.nextMonth(from: date)!)!)!
    }
    
    func periodStart(ending periodEnd: Date) -> Date? {
        return self.nextDay(from: self.previousMonth(from: periodEnd)!)
    }
    
    func periodEnd(starting periodStart: Date) -> Date? {
        return self.nextMonth(from: self.previousDay(from: periodStart)!)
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
