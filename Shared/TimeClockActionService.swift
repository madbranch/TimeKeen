import Foundation
import SwiftData

enum TimeClockActionError: LocalizedError, CustomLocalizedStringResourceConvertible, Equatable {
    case unavailable
    case alreadyClockedIn
    case notWorking
    case missingClockInDate
    case invalidClockInDate
    case invalidClockOutDate
    case futureTime
    case sessionChanged
    case staleControl
    case correctionFailed
    case persistenceUnavailable

    var errorDescription: String? {
        String(localized: localizedStringResource)
    }

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .unavailable:
            return LocalizedStringResource(
                "timeclock.error.unavailable",
                defaultValue: "Time clock data is unavailable.",
                comment: "Time clock data is unavailable.")
        case .alreadyClockedIn:
            return LocalizedStringResource(
                "timeclock.error.alreadyClockedIn",
                defaultValue: "You're already clocked in.",
                comment: "User is already clocked in.")
        case .notWorking:
            return LocalizedStringResource(
                "timeclock.error.notWorking",
                defaultValue: "You're not working.",
                comment: "User is not currently working.")
        case .missingClockInDate:
            return LocalizedStringResource(
                "timeclock.error.missingClockInDate",
                defaultValue: "You're not properly clocked in.",
                comment: "Missing clock-in date.")
        case .invalidClockInDate:
            return "Choose an earlier start time."
        case .futureTime:
            return "Choose a time that isn’t in the future."
        case .invalidClockOutDate:
            return LocalizedStringResource(
                "timeclock.error.invalidClockOutDate",
                defaultValue: "Clock out time must be after clock in time.",
                comment: "Invalid clock-out date.")
        case .sessionChanged:
            return "This session has changed. Reopen it to adjust the time."
        case .staleControl:
            return "The clock just changed. Check its status and try again."
        case .correctionFailed:
            return "Couldn’t save the new time. Please try again."
        case .persistenceUnavailable:
            return LocalizedStringResource(
                "timeclock.error.persistenceUnavailable",
                defaultValue: "Clock out isn't available on this device right now.",
                comment: "Persistence unavailable.")
        }
    }
}

struct TimeClockMutationResult {
    let effectiveDate: Date
    let snapshot: TimeClockSnapshot
}

protocol TimeClockActionHandling {
    func loadSnapshot(now: Date) -> TimeClockSnapshot
    func roundedDate(for date: Date) -> Date
    func clockIn(at date: Date, confirmedAt: Date?) -> Result<TimeClockMutationResult, TimeClockActionError>
    func clockInNow(now: Date) -> Result<TimeClockMutationResult, TimeClockActionError>
    func clockOut(at date: Date, notes: String?, confirmedAt: Date?) -> Result<TimeClockMutationResult, TimeClockActionError>
    func clockOutNow(now: Date, notes: String?) -> Result<TimeClockMutationResult, TimeClockActionError>
}

final class TimeClockActionService: TimeClockActionHandling {
    typealias ClockOutPersistence = (TimeEntry) throws -> Void
    typealias WidgetReloader = () -> Void

    private let userDefaults: UserDefaults?
    private let calendar: Calendar
    private let persistClockOut: ClockOutPersistence?
    let reloadWidgets: WidgetReloader

    init(
        userDefaults: UserDefaults? = SharedData.userDefaults,
        calendar: Calendar = .current,
        persistClockOut: ClockOutPersistence? = nil,
        reloadWidgets: @escaping WidgetReloader = {}
    ) {
        self.userDefaults = userDefaults
        self.calendar = calendar
        self.persistClockOut = persistClockOut
        self.reloadWidgets = reloadWidgets
    }

    func loadSnapshot(now: Date) -> TimeClockSnapshot {
        guard let userDefaults else {
            return .unavailable
        }

        let revision = userDefaults.string(forKey: SharedData.Keys.clockRevision.rawValue).flatMap(UUID.init(uuidString:))
        let lastTap = userDefaults.date(forKey: SharedData.Keys.lastClockTap.rawValue)
        switch userDefaults.clockInState {
        case .clockedInTakingABreak:
            // A legacy session awaiting migration cannot safely accept either action.
            return .unavailable
        case .clockedOut:
            return TimeClockSnapshot(
                clockInState: .clockedOut,
                clockInDate: nil,
                clockInDuration: .zero,
                sinceClockIn: .zero,
                canClockIn: true,
                canClockOut: false,
                lastClockOutID: userDefaults.lastClockOutID,
                revision: revision,
                lastTap: lastTap
            )
        case .clockedInWorking:
            guard let clockInDate = userDefaults.clockInDate else { return .unavailable }
            let sinceClockIn = clockInDate.distance(to: now)
            let legacyBreaks = userDefaults.breaks?.map(\.dateInterval) ?? []
            return TimeClockSnapshot(
                clockInState: .clockedInWorking,
                clockInDate: clockInDate,
                clockInDuration: sinceClockIn - legacyBreaks.reduce(0) { $0 + $1.duration },
                sinceClockIn: sinceClockIn,
                canClockIn: false,
                canClockOut: true,
                legacyBreaks: legacyBreaks,
                revision: revision,
                lastTap: lastTap
            )
        }
    }

    var minuteInterval: Int { userDefaults?.minuteInterval ?? 15 }

    func roundedDate(for date: Date) -> Date {
        calendar.getRoundedDate(minuteInterval: minuteInterval, from: date)
    }

    // Edits change the recorded hours but keep the identity and original
    // tap time of the session that the Watch saw.
    private func recordTransition(_ state: ClockInState, at date: Date, in defaults: UserDefaults) {
        defaults.set(UUID().uuidString, forKey: SharedData.Keys.clockRevision.rawValue)
        defaults.set(date, forKey: SharedData.Keys.lastClockTap.rawValue)
        defaults.clockInState = state
    }

    // Picker confirmations carry an exact work time and a separate tap time.
    // Raw taps from controls, shortcuts and older Watch builds still need rounding.
    func clockIn(at date: Date, confirmedAt: Date? = nil) -> Result<TimeClockMutationResult, TimeClockActionError> {
        guard let userDefaults else {
            return .failure(.unavailable)
        }

        guard userDefaults.clockInState == .clockedOut else {
            return .failure(.alreadyClockedIn)
        }

        let clockInDate = confirmedAt == nil ? roundedDate(for: date) : date
        userDefaults.notes = ""
        userDefaults.breaks = nil
        userDefaults.breakStart = nil
        userDefaults.lastClockOutID = nil
        userDefaults.actualClockInDate = min(date, confirmedAt ?? date)
        userDefaults.clockInDate = clockInDate
        recordTransition(.clockedInWorking, at: confirmedAt ?? date, in: userDefaults)
        reloadWidgets()

        return .success(TimeClockMutationResult(
            effectiveDate: clockInDate,
            snapshot: loadSnapshot(now: confirmedAt ?? date)
        ))
    }

    func clockInNow(now: Date) -> Result<TimeClockMutationResult, TimeClockActionError> {
        clockIn(at: now)
    }

    func editStart(from original: Date, to date: Date, now: Date) -> Result<Void, TimeClockActionError> {
        guard let userDefaults else { return .failure(.unavailable) }
        guard userDefaults.clockInState == .clockedInWorking, userDefaults.clockInDate == original else {
            return .failure(.sessionChanged)
        }
        let start = roundedDate(for: date)
        guard (userDefaults.breaks ?? []).allSatisfy({ start <= $0.start }) else {
            return .failure(.invalidClockInDate)
        }
        if start != original {
            userDefaults.actualClockInDate = min(date, now)
            userDefaults.clockInDate = start
            reloadWidgets()
        }
        return .success(())
    }

    func clockOut(at date: Date, notes: String? = nil, confirmedAt: Date? = nil) -> Result<TimeClockMutationResult, TimeClockActionError> {
        guard let userDefaults else {
            return .failure(.unavailable)
        }

        guard userDefaults.clockInState == .clockedInWorking else {
            return .failure(.notWorking)
        }

        guard let clockInDate = userDefaults.clockInDate else {
            return .failure(.missingClockInDate)
        }

        guard let persistClockOut else {
            return .failure(.persistenceUnavailable)
        }

        let clockOutDate = confirmedAt == nil
            ? calendar.roundedClockOut(at: date, start: clockInDate, minuteInterval: userDefaults.minuteInterval)
            : date
        guard clockOutDate > clockInDate,
              confirmedAt != nil || date >= (userDefaults.actualClockInDate ?? date) else {
            return .failure(.invalidClockOutDate)
        }

        let breaks = userDefaults.breaks ?? []
        guard breaks.allSatisfy({ clockInDate <= $0.start && $0.end <= clockOutDate }) else {
            return .failure(.invalidClockOutDate)
        }

        let timeEntry = TimeEntry(from: clockInDate, to: clockOutDate, notes: notes ?? userDefaults.notes ?? "")
        timeEntry.breaks = breaks

        do {
            try persistClockOut(timeEntry)
        } catch {
            return .failure(.persistenceUnavailable)
        }

        userDefaults.breakStart = nil
        userDefaults.breaks = nil
        // Remember the saved session, even if its dates were backdated
        // or another entry has the same rounded end.
        userDefaults.lastClockOutID = timeEntry.persistentModelID
        recordTransition(.clockedOut, at: confirmedAt ?? date, in: userDefaults)
        userDefaults.clockInDate = nil
        userDefaults.actualClockInDate = nil
        userDefaults.notes = nil
        reloadWidgets()

        return .success(TimeClockMutationResult(
            effectiveDate: clockOutDate,
            snapshot: loadSnapshot(now: clockOutDate)
        ))
    }

    func editEnd(of entry: TimeEntry, from original: Date, to date: Date) throws {
        guard let userDefaults,
              userDefaults.clockInState == .clockedOut,
              let context = entry.modelContext, !entry.isDeleted,
              entry.persistentModelID == userDefaults.lastClockOutID,
              entry.end == original else {
            throw TimeClockActionError.sessionChanged
        }

        let end = roundedDate(for: date)
        guard end > entry.start, entry.breaks.allSatisfy({ $0.end <= end }) else {
            throw TimeClockActionError.invalidClockOutDate
        }
        guard end != original else { return }

        entry.end = end
        do {
            try context.save()
        } catch {
            entry.end = original
            throw TimeClockActionError.correctionFailed
        }
        reloadWidgets()
    }

    func clockOutNow(now: Date, notes: String? = nil) -> Result<TimeClockMutationResult, TimeClockActionError> {
        clockOut(at: now, notes: notes)
    }
}
