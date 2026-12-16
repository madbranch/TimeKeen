import AppIntents
import SwiftData
import XCTest
@testable import TimeKeen

@MainActor
final class ClockShortcutTests: XCTestCase {
    private struct FixedDate: DateProvider {
        let now: Date
    }

    private func makeShortcuts(now: Date, failSave: Bool = false) throws -> ClockShortcuts {
        let suite = "ClockShortcutTests-\(UUID())"
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let context = ModelContext(Previewing.modelContainer)
        let service = TimeClockActionService(userDefaults: settings, persistClockOut: { entry in
            if failSave { throw CocoaError(.fileWriteUnknown) }
            try context.transaction { context.insert(entry) }
        })
        return ClockShortcuts(clock: TimeClockManager(service: service), context: context,
                              settings: settings, dateProvider: FixedDate(now: now))
    }

    private func status(_ shortcuts: ClockShortcuts) async throws -> ClockStatus {
        let intent = GetClockStatus()
        intent.shortcuts = shortcuts
        let result = try await intent.perform()
        return try XCTUnwrap(result.value)
    }

    private func progress(_ shortcuts: ClockShortcuts) async throws -> WorkProgress {
        let intent = GetWorkProgress()
        intent.shortcuts = shortcuts
        let result = try await intent.perform()
        return try XCTUnwrap(result.value)
    }

    private func record(_ action: WorkAction, _ shortcuts: ClockShortcuts, when: Date? = nil) async throws -> Date {
        switch action {
        case .clockIn:
            let intent = ClockIn()
            intent.shortcuts = shortcuts
            intent.when = when
            let result = try await intent.perform()
            return try XCTUnwrap(result.value)
        case .clockOut:
            let intent = ClockOut()
            intent.shortcuts = shortcuts
            intent.when = when
            let result = try await intent.perform()
            return try XCTUnwrap(result.value)
        }
    }

    func testCanadianFrenchPhrasesBelongToTheExpectedShortcuts() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "AppShortcuts", withExtension: "strings",
                                                subdirectory: nil, localization: "fr"))
        let strings = try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: url))
        XCTAssertEqual(Set(strings.values).count, strings.count, "A phrase must identify a single shortcut")
        let examples = [
            "Clock me in with": ["Je commence ma job dans", "Je commence mon shift dans"],
            "Finish work with": ["Arrête de travailler dans", "J’arrête de travailler dans",
                                 "J’ai fini ma job dans", "J’ai fini mon shift dans"],
            "Am I clocked in with": ["Est-ce que j’ai punché dans", "Je suis-tu encore punché dans"],
            "How much have I worked with": ["J’ai-tu fait mes heures dans", "Il me manque combien d’heures dans"]
        ]
        for (shortcut, phrases) in examples {
            let values = strings.filter { $0.key.contains("\(shortcut) ${applicationName}") }.values
            for phrase in phrases {
                XCTAssertTrue(values.contains("\(phrase) ${applicationName}"), "Missing ‘\(phrase)’ for ‘\(shortcut)’")
            }
        }
    }

    func testClockActionsReturnSavedTimesIncludingMinimumIntervalAndBackdating() async throws {
        let now = FakeDateProvider().now // 09:41
        let shortcuts = try makeShortcuts(now: now)
        let start = try await record(.clockIn, shortcuts, when: now - 60)
        let end = try await record(.clockOut, shortcuts)
        let entry = try XCTUnwrap(shortcuts.context.fetch(FetchDescriptor<TimeEntry>()).first)
        XCTAssertEqual(start, now + 4 * 60)
        XCTAssertEqual(end, start + 900)
        XCTAssertEqual(entry.start, start)
        XCTAssertEqual(entry.end, end)

        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        let input = try shortcuts.record(.clockIn, when: yesterday - 3600)
        let output = try shortcuts.record(.clockOut, when: yesterday)
        for recording in [input, output] {
            let time = recording.date.formatted(date: .abbreviated, time: .shortened)
            XCTAssertTrue(String(localized: recording.confirmation).contains(time))
        }
    }

    func testActionsThrowLocalizedErrorsAndKeepRunningSessionOnFailure() async throws {
        let now = FakeDateProvider().now
        let shortcuts = try makeShortcuts(now: now, failSave: true)
        func expect(_ error: TimeClockActionError, _ action: WorkAction, when: Date? = nil) async {
            do {
                _ = try await record(action, shortcuts, when: when)
                XCTFail("Unexpected success for \(action)")
            } catch let failure {
                XCTAssertEqual(failure as? TimeClockActionError, error)
                XCTAssertFalse(error.localizedDescription.isEmpty)
                let french = Bundle.main.path(forResource: "fr", ofType: "lproj").flatMap(Bundle.init(path:))
                let key = error.localizedStringResource.key
                XCTAssertNotEqual(french?.localizedString(forKey: key, value: nil, table: nil) ?? key, key)
            }
        }
        await expect(.notWorking, .clockOut)
        await expect(.futureTime, .clockIn, when: now + 60)
        let start = try await record(.clockIn, shortcuts, when: now - 3600)
        await expect(.alreadyClockedIn, .clockIn)
        await expect(.invalidClockOutDate, .clockOut, when: now - 7200)
        await expect(.futureTime, .clockOut, when: now + 60)
        await expect(.persistenceUnavailable, .clockOut)
        let after = try await status(shortcuts)
        XCTAssertEqual(after.start, start)
        XCTAssertTrue(after.isClockedIn)
        XCTAssertEqual(try shortcuts.context.fetchCount(FetchDescriptor<TimeEntry>()), 0)
    }

    func testRepeatedWorkFocusTriggersOnlyStartOnceAndNeverStopWork() async throws {
        let shortcuts = try makeShortcuts(now: FakeDateProvider().now)
        // Mirror the two If branches in Shortcuts using the returned Boolean.
        func workFocusChanged(isOn: Bool) async throws -> Bool {
            let running = try await status(shortcuts).isClockedIn
            if isOn && !running { _ = try await record(.clockIn, shortcuts) }
            return !isOn && running
        }
        for isOn in [false, true, true, false, false, true] {
            let wasRunning = shortcuts.clock.snapshot.canClockOut
            let revision = shortcuts.clock.snapshot.revision
            let offerReminder = try await workFocusChanged(isOn: isOn)
            XCTAssertEqual(offerReminder, !isOn && wasRunning)
            if wasRunning { XCTAssertEqual(shortcuts.clock.snapshot.revision, revision) }
        }
        _ = try await record(.clockOut, shortcuts)
        let offerReminder = try await workFocusChanged(isOn: false)
        XCTAssertFalse(offerReminder)
        let entries = try shortcuts.context.fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.onTheClock, 900)
    }

    func testControlIntentUsesPhoneClockAndRejectsRepeatedDelivery() async throws {
        let shortcuts = try makeShortcuts(now: .now)
        let value = try ClockControlValue(snapshot: shortcuts.clock.snapshot)
        let intent = ClockControlIntent(value)
        intent.clock = shortcuts.clock
        _ = try await intent.perform()
        let revision = shortcuts.clock.snapshot.revision
        XCTAssertTrue(shortcuts.clock.snapshot.canClockOut)
        do {
            _ = try await intent.perform()
            XCTFail("Replaying a control must fail")
        } catch {
            XCTAssertEqual(error as? TimeClockActionError, .staleControl)
        }
        XCTAssertEqual(shortcuts.clock.snapshot.revision, revision)
        XCTAssertEqual(try shortcuts.context.fetchCount(FetchDescriptor<TimeEntry>()), 0)
    }

    func testQueriesMatchClockForEmptyWeekAndCorrectedRunningSession() async throws {
        let now = FakeDateProvider().now
        let shortcuts = try makeShortcuts(now: now)
        let clock = shortcuts.clock
        let stopped = try await status(shortcuts)
        XCTAssertFalse(stopped.isClockedIn)
        XCTAssertNil(stopped.start)
        XCTAssertEqual(stopped.elapsed.value, 0)
        let empty = try await progress(shortcuts)
        XCTAssertEqual(empty.today.value, 0)
        XCTAssertEqual(empty.worked.value, 0)
        XCTAssertEqual(empty.remaining.converted(to: .hours).value, 40)

        let start = try clock.perform(.clockIn, at: now).get().effectiveDate
        XCTAssertGreaterThan(start, now)
        let running = try await status(shortcuts)
        XCTAssertTrue(running.isClockedIn)
        XCTAssertEqual(running.start, start)
        XCTAssertEqual(running.elapsed.value, 0)
        let beforeStart = try await progress(shortcuts)
        XCTAssertEqual(beforeStart.worked.value, 0)

        let corrected = start - 1800
        try clock.editStart(from: start, to: corrected, now: now)
        let updated = try await status(shortcuts)
        XCTAssertEqual(updated.start, corrected)
        XCTAssertEqual(updated.elapsed.value, clock.clockInDuration)
        XCTAssertEqual(updated.elapsed.converted(to: .minutes).value, 26)
        let hours = try await progress(shortcuts)
        XCTAssertEqual(hours.today.value, 26 * 60)
        XCTAssertEqual(hours.worked.value, 26 * 60)
        XCTAssertEqual(hours.remaining.value, 40 * 3600 - 26 * 60)
    }

    func testWorkProgressUsesConfiguredWeekAndCorrectedSavedTimes() async throws {
        let now = FakeDateProvider().now // Wednesday
        let midnight = Calendar.current.startOfDay(for: now)
        let shortcuts = try makeShortcuts(now: now)
        shortcuts.settings.timesheetSchedule = TimesheetSchedule(frequency: .Biweekly, firstWeekday: 4)
        shortcuts.settings.weeklyTargetMinutes = 60
        let clock = shortcuts.clock
        _ = try clock.perform(.clockIn, at: midnight - 3600).get()
        _ = try clock.perform(.clockOut, at: midnight + 3600).get()
        let onTarget = try await progress(shortcuts)
        XCTAssertEqual(onTarget.weekStart, midnight)
        XCTAssertEqual(onTarget.worked.value, 3600)
        XCTAssertEqual(onTarget.remaining.value, 0)
        XCTAssertEqual(onTarget.overTarget.value, 0)

        let entry = try XCTUnwrap(shortcuts.context.fetch(FetchDescriptor<TimeEntry>()).first)
        try clock.editEnd(of: entry, from: entry.end, to: midnight + 4500)
        _ = try clock.perform(.clockIn, at: midnight + 8 * 3600).get()
        let updated = try await progress(shortcuts)
        let expected = WeeklyProgress(containing: now, entries: [entry], targetMinutes: 60,
                                      clock: clock.snapshot, calendar: shortcuts.settings.timesheetSchedule.workWeek(in: .current))
        XCTAssertEqual(updated.today.value, expected.today)
        XCTAssertEqual(updated.worked.value, expected.worked)
        XCTAssertEqual(updated.target.value, expected.target)
        XCTAssertEqual(updated.overTarget.value, expected.overTarget)
        XCTAssertEqual(updated.remaining.value, 0)
    }
}
