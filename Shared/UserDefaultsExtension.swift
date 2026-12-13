import Foundation
import SwiftData

extension UserDefaults {
    func date(forKey defaultName: String) -> Date? {
        let value = object(forKey: defaultName)
        // Older @AppStorage builds wrote Date.rawValue as a string.
        if let text = value as? String, let seconds = Double(text), seconds.isFinite {
            return Date(timeIntervalSinceReferenceDate: seconds)
        }
        return value as? Date
    }
    
    var minuteInterval: Int {
        get {
            let result = self.integer(forKey: SharedData.Keys.minuteInterval.rawValue)
            
            return result > 0 ? result : 15
        }
        set(newMinuteInterval) {
            if newMinuteInterval <= 0 {
                self.removeObject(forKey: SharedData.Keys.minuteInterval.rawValue)
                return
            }
            
            self.set(newMinuteInterval, forKey: SharedData.Keys.minuteInterval.rawValue)
        }
    }
    
    var weeklyTargetMinutes: Int {
        get {
            let minutes = integer(forKey: SharedData.Keys.weeklyTargetMinutes.rawValue)
            return WeeklyTarget.minuteRange.contains(minutes) ? minutes : WeeklyTarget.defaultMinutes
        }
        set {
            set(newValue, forKey: SharedData.Keys.weeklyTargetMinutes.rawValue)
        }
    }

    var timesheetSchedule: TimesheetSchedule {
        get {
            if let data = data(forKey: SharedData.Keys.timesheetSchedule.rawValue),
               let saved = try? JSONDecoder().decode(TimesheetSchedule.self, from: data) {
                return saved
            }

            // Existing installs stored a frequency and a date marking the last
            // day of a timesheet. Preserve those keys for older builds.
            let raw = string(forKey: SharedData.Keys.payPeriodSchedule.rawValue)
            let frequency = raw.flatMap(PayPeriodSchedule.init(rawValue:)) ?? .Weekly
            let calendar = Calendar.current
            let end = endOfLastPayPeriod
            let week = frequency.workWeekCalendar(periodEnd: end, calendar: calendar)
            var schedule = TimesheetSchedule(frequency: frequency, firstWeekday: week.firstWeekday)
            switch frequency {
            case .Biweekly, .EveryFourWeeks:
                schedule.cycleStart = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end))!
            case .Monthly:
                schedule.monthlyEndDay = calendar.component(.day, from: end)
            case .Weekly, .FirstAndSixteenth:
                break
            }
            return schedule
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                set(data, forKey: SharedData.Keys.timesheetSchedule.rawValue)
            }
        }
    }

    var endOfLastPayPeriod: Date {
        get {
            return self.date(forKey: SharedData.Keys.endOfLastPayPeriod.rawValue) ?? Calendar.current.date(from: DateComponents(year: 2024, month: 07, day: 21))!
        }
        set(newEndOfLastPayPeriod) {
            self.set(newEndOfLastPayPeriod, forKey: SharedData.Keys.endOfLastPayPeriod.rawValue)
        }
    }
    
    var breaks: [BreakEntry]? {
        get {
            guard let text = self.string(forKey: SharedData.Keys.breaks.rawValue) else {
                return nil
            }
            
            return [BreakEntry](rawValue: text)
        }
        set(newBreaks) {
            guard let breaks = newBreaks else {
                self.removeObject(forKey: SharedData.Keys.breaks.rawValue)
                return
            }
            
            self.set(breaks.rawValue, forKey: SharedData.Keys.breaks.rawValue)
        }
    }
    
    var breakStart: Date? {
        get {
            return self.date(forKey: SharedData.Keys.breakStart.rawValue)
        }
        set(newBreakStart) {
            guard let breakStart = newBreakStart else {
                self.removeObject(forKey: SharedData.Keys.breakStart.rawValue)
                return
            }
            
            self.set(breakStart, forKey: SharedData.Keys.breakStart.rawValue)
        }
    }
    
    var notes: String? {
        get {
            return self.string(forKey: SharedData.Keys.notes.rawValue)
        }
        set(newNotes) {
            guard let notes = newNotes else {
                self.removeObject(forKey: SharedData.Keys.notes.rawValue)
                return
            }
            
            self.set(notes, forKey: SharedData.Keys.notes.rawValue)
        }
    }
    
    var lastClockOutID: PersistentIdentifier? {
        get {
            guard let data = data(forKey: SharedData.Keys.lastClockOutID.rawValue) else { return nil }
            return try? JSONDecoder().decode(PersistentIdentifier.self, from: data)
        }
        set {
            let data = newValue.flatMap { try? JSONEncoder().encode($0) }
            set(data, forKey: SharedData.Keys.lastClockOutID.rawValue)
        }
    }

    var actualClockInDate: Date? {
        get { date(forKey: SharedData.Keys.actualClockInDate.rawValue) }
        set { set(newValue, forKey: SharedData.Keys.actualClockInDate.rawValue) }
    }

    var clockInDate: Date? {
        get {
            return self.date(forKey: SharedData.Keys.clockInDate.rawValue)
        }
        set(newClockInDate) {
            guard let clockInDate = newClockInDate else {
                self.removeObject(forKey: SharedData.Keys.clockInDate.rawValue)
                return
            }
            self.set(clockInDate, forKey: SharedData.Keys.clockInDate.rawValue)
        }
    }
    
    var clockInState: ClockInState {
        get {
            guard let rawValue = self.string(forKey: SharedData.Keys.clockInState.rawValue) else {
                return .clockedOut
            }
            
            return ClockInState(rawValue: rawValue) ?? .clockedOut
        }
        set(newClockInState) {
            self.set(newClockInState.rawValue, forKey: SharedData.Keys.clockInState.rawValue)
        }
    }
    
    var hasLaunchedBefore: Bool {
        get {
            return self.bool(forKey: SharedData.Keys.hasLaunchedBefore.rawValue)
        }
        set(newHasLaunchedBefore) {
            self.set(newHasLaunchedBefore, forKey: SharedData.Keys.hasLaunchedBefore.rawValue)
        }
    }
    
    var timeCategoryId: PersistentIdentifier? {
        get {
            guard let savedIdData = self.object(forKey: SharedData.Keys.timeCategoryId.rawValue) as? Data else {
                return nil;
            }
            let decoder = JSONDecoder()
            guard let savedId = try? decoder.decode(PersistentIdentifier.self, from: savedIdData) else {
                return nil
            }
            return savedId
        }
        set(newValue) {
            guard let idToSave = newValue else {
                self.removeObject(forKey: SharedData.Keys.timeCategoryId.rawValue)
                return
            }
            let encoder = JSONEncoder()
            guard let encoded = try? encoder.encode(idToSave) else {
                return
            }
            self.set(encoded, forKey: SharedData.Keys.timeCategoryId.rawValue)
        }
    }
}
