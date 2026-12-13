import Foundation

struct DayGroup: Identifiable {
    let id: Date // The date-only component representing the day
    let entries: [TimeEntry]
    
    var first: TimeEntry? { entries.first }
}

extension Array where Element == TimeEntry {
    func groupByDay() -> [DayGroup] {
        guard let first = self.first,
              let firstDay = Calendar.current.dateOnly(from: first.start) else {
            return []
        }
        
        var result = [DayGroup]()
        let calendar = Calendar.current
        var day = firstDay
        var dailyTimeEntries = [TimeEntry]()
        
        for timeEntry in self {
            guard let currentDay = calendar.dateOnly(from: timeEntry.start) else {
                continue
            }
            
            if day == currentDay {
                dailyTimeEntries.append(timeEntry)
            } else {
                result.append(DayGroup(id: day, entries: dailyTimeEntries))
                day = currentDay
                dailyTimeEntries = [timeEntry]
            }
        }
        
        result.append(DayGroup(id: day, entries: dailyTimeEntries))
        return result
    }
    
    func group(by schedule: TimesheetSchedule, calendar: Calendar = .current) -> [PayPeriod] {
        // Entries come from the history query in descending start order.
        var result = [PayPeriod]()
        for entry in self {
            if let last = result.last, last.range.contains(entry.start) {
                result[result.count - 1].timeEntries.append(entry)
            } else {
                let range = schedule.range(containing: entry.start, calendar: calendar)
                result.append(PayPeriod(range: range, timeEntries: [entry]))
            }
        }
        return result
    }
}
