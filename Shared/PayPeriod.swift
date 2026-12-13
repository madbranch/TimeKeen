import Foundation

struct PayPeriod: Identifiable, Hashable {
    var id: ClosedRange<Date> { return range }
    
    var range: ClosedRange<Date>
    var timeEntries: [TimeEntry]
    
    var worked: TimeInterval {
        let interval = range.timesheetInterval
        return timeEntries.reduce(0) { $0 + $1.onTheClock(during: interval) }
    }

    init(range: ClosedRange<Date>, timeEntries: [TimeEntry]) {
        self.range = range
        self.timeEntries = timeEntries
    }
}

extension ClosedRange where Bound == Date {
    // TimesheetSchedule ends at 23:59:59. Elapsed time runs to the next midnight.
    var timesheetInterval: DateInterval {
        DateInterval(start: lowerBound, end: upperBound + 1)
    }
}
