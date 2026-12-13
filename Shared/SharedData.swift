import Foundation

enum WeeklyTarget {
    static let defaultMinutes = 40 * 60
    static let stepMinutes = 15
    static let minuteRange = stepMinutes...(7 * 24 * 60)
}

class SharedData {
    static var userDefaults: UserDefaults? { UserDefaults(suiteName: "group.com.timekeen.maingroup") }
    
    enum Keys: String, CaseIterable {
        case minuteInterval = "MinuteInterval"
        case weeklyTargetMinutes = "WeeklyTargetMinutes"
        case timesheetSchedule = "TimesheetSchedule"
        case payPeriodSchedule = "PayPeriodSchedule"
        case endOfLastPayPeriod = "EndOfLastPayPeriod"
        case breaks = "Breaks"
        case breakStart = "BreakStart"
        case notes = "Notes"
        case lastClockOutID = "LastClockOutID"
        case actualClockInDate = "ActualClockInDate"
        case clockInDate = "ClockInDate"
        case clockInState = "ClockInState"
        case clockRevision = "ClockRevision"
        case lastClockTap = "LastClockTap"
        case categories = "Categories"
        case hasLaunchedBefore = "HasLaunchedBefore"
        case timeCategoryId = "TimeCategoryId"
    }
}
