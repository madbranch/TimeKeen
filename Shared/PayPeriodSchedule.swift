import Foundation

enum PayPeriodSchedule: String, Codable {
    case Weekly
    case Biweekly
    case Monthly
    case EveryFourWeeks
    case FirstAndSixteenth

    func workWeekCalendar(periodEnd: Date, calendar: Calendar) -> Calendar {
        switch self {
        case .Weekly, .Biweekly, .EveryFourWeeks:
            var workWeek = calendar
            let lastWeekday = calendar.component(.weekday, from: periodEnd)
            workWeek.firstWeekday = lastWeekday % calendar.weekdaySymbols.count + 1
            return workWeek
        case .Monthly, .FirstAndSixteenth:
            // A day of the month doesn't establish a recurring weekday.
            return calendar
        }
    }
}

struct TimesheetSchedule: Codable, Equatable {
    var frequency: PayPeriodSchedule = .Weekly
    var firstWeekday = 2 // Monday
    var cycleStart = Date.now
    var monthlyEndDay = 31

    func workWeek(in calendar: Calendar) -> Calendar {
        var week = calendar
        week.firstWeekday = firstWeekday
        return week
    }

    mutating func setCycleStart(_ date: Date, calendar: Calendar) {
        firstWeekday = calendar.component(.weekday, from: date)
        cycleStart = calendar.startOfDay(for: date)
    }

    func range(containing date: Date, calendar: Calendar = .current) -> ClosedRange<Date> {
        let calendar = workWeek(in: calendar)
        let start: Date
        let next: Date
        switch frequency {
        case .Weekly:
            let week = calendar.dateInterval(of: .weekOfYear, for: date)!
            start = week.start
            next = week.end
        case .Biweekly, .EveryFourWeeks:
            let days = frequency == .Biweekly ? 14 : 28
            let anchor = calendar.dateInterval(of: .weekOfYear, for: cycleStart)!.start
            let today = calendar.startOfDay(for: date)
            let distance = calendar.dateComponents([.day], from: anchor, to: today).day!
            // A date before the chosen start still belongs to a complete earlier cycle.
            let offset = (distance % days + days) % days
            start = calendar.date(byAdding: .day, value: -offset, to: today)!
            next = calendar.date(byAdding: .day, value: days, to: start)!
        case .Monthly:
            let month = calendar.dateInterval(of: .month, for: date)!.start
            // Clamp each month independently so February never shifts March's end day.
            func afterEnd(in offset: Int) -> Date {
                let first = calendar.date(byAdding: .month, value: offset, to: month)!
                let days = calendar.range(of: .day, in: .month, for: first)!.count
                return calendar.date(byAdding: .day, value: min(monthlyEndDay, days), to: first)!
            }
            let boundary = afterEnd(in: 0)
            start = date < boundary ? afterEnd(in: -1) : boundary
            next = date < boundary ? boundary : afterEnd(in: 1)
        case .FirstAndSixteenth:
            let month = calendar.dateInterval(of: .month, for: date)!
            let sixteenth = calendar.date(byAdding: .day, value: 15, to: month.start)!
            start = date < sixteenth ? month.start : sixteenth
            next = date < sixteenth ? sixteenth : month.end
        }
        return start...next.addingTimeInterval(-1)
    }
}
