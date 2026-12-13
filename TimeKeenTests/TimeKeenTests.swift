import XCTest
import SwiftData
@testable import TimeKeen

final class TimeKeenTests: XCTestCase {
    private var suiteName: String!
    private var userDefaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "TimeKeenTests-\(UUID().uuidString)"
        userDefaults = UserDefaults(suiteName: suiteName)
        userDefaults.removePersistentDomain(forName: suiteName)
        userDefaults.minuteInterval = 15
    }

    override func tearDownWithError() throws {
        userDefaults.removePersistentDomain(forName: suiteName)
        userDefaults = nil
        suiteName = nil
    }

    func testClockInRoundsAndUpdatesState() throws {
        let service = makeService()
        let sourceDate = makeDate(hour: 9, minute: 8)

        let result = try XCTUnwrap(try? service.clockIn(at: sourceDate).get())

        XCTAssertEqual(result.effectiveDate, makeDate(hour: 9, minute: 15))
        XCTAssertEqual(userDefaults.clockInState, .clockedInWorking)
        XCTAssertEqual(userDefaults.clockInDate, makeDate(hour: 9, minute: 15))
        XCTAssertEqual(result.snapshot.clockInState, .clockedInWorking)
        XCTAssertTrue(result.snapshot.canClockOut)
    }

    func testClockInFailsWhenAlreadyClockedIn() {
        userDefaults.clockInState = .clockedInWorking
        userDefaults.clockInDate = makeDate(hour: 9, minute: 0)
        let service = makeService()

        let result = service.clockIn(at: makeDate(hour: 9, minute: 10))

        switch result {
        case .success:
            XCTFail("Expected clock in to fail when already clocked in.")
        case let .failure(error):
            XCTAssertEqual(error, .alreadyClockedIn)
        }
    }

    func testClockOutPersistsEntryAndClearsState() throws {
        userDefaults.clockInState = .clockedInWorking
        userDefaults.clockInDate = makeDate(hour: 9, minute: 0)
        userDefaults.notes = "Shift"
        var persistedEntry: TimeEntry?
        let service = makeService { persistedEntry = $0 }

        let result = try XCTUnwrap(try? service.clockOut(at: makeDate(hour: 17, minute: 2), notes: nil).get())

        XCTAssertEqual(result.effectiveDate, makeDate(hour: 17, minute: 0))
        XCTAssertEqual(userDefaults.clockInState, .clockedOut)
        XCTAssertTrue(userDefaults.breaks?.isEmpty ?? true)
        XCTAssertNotNil(persistedEntry)
        XCTAssertEqual(persistedEntry?.start, makeDate(hour: 9, minute: 0))
        XCTAssertEqual(persistedEntry?.end, makeDate(hour: 17, minute: 0))
        XCTAssertEqual(persistedEntry?.notes, "Shift")
        XCTAssertFalse(result.snapshot.canClockOut)
    }

    func testTwoSessionsOnTheSameDayTotalEightHours() throws {
        var entries = [TimeEntry]()
        let service = makeService { entries.append($0) }

        _ = try service.clockIn(at: makeDate(hour: 8, minute: 0)).get()
        _ = try service.clockOut(at: makeDate(hour: 12, minute: 0)).get()
        _ = try service.clockIn(at: makeDate(hour: 13, minute: 0)).get()
        _ = try service.clockOut(at: makeDate(hour: 17, minute: 0)).get()

        let days = entries.groupByDay()
        XCTAssertEqual(days.count, 1)
        let day = try XCTUnwrap(days.first)
        XCTAssertEqual(day.entries.count, 2)
        XCTAssertEqual(day.entries.totalOnTheClock, 8 * 3_600)
    }

    func testLegacyEntryWithOneHourLunchBreakTotalsEightHours() {
        let entry = TimeEntry(from: makeDate(hour: 8, minute: 0), to: makeDate(hour: 17, minute: 0))
        entry.breaks.append(BreakEntry(start: makeDate(hour: 12, minute: 0), end: makeDate(hour: 13, minute: 0)))

        XCTAssertEqual([entry].totalOnTheClock, 8 * 3_600)
    }

    func testEntryEditsKeepLegacyDeductionsWithinTheSession() {
        let entry = TimeEntry(from: makeDate(hour: 8, minute: 0), to: makeDate(hour: 17, minute: 0))
        XCTAssertEqual(entry.latestStart, entry.end)
        XCTAssertEqual(entry.earliestEnd, entry.start)

        entry.breaks = [
            BreakEntry(start: makeDate(hour: 12, minute: 0), end: makeDate(hour: 13, minute: 0)),
            BreakEntry(start: makeDate(hour: 10, minute: 0), end: makeDate(hour: 10, minute: 15))
        ]
        XCTAssertEqual(entry.latestStart, makeDate(hour: 10, minute: 0))
        XCTAssertEqual(entry.earliestEnd, makeDate(hour: 13, minute: 0))
    }

    func testCompletedLegacyEntrySurvivesUpgradeRelaunchAndExport() throws {
        let url = try makeStoreURL()
        let start = makeDate(hour: 8, minute: 0)
        let end = makeDate(hour: 17, minute: 0)
        let notes = "Review, \"café\"\nFollow-up"
        do {
            let context = ModelContext(try openStore(url))
            let entry = TimeEntry(from: start, to: end, notes: notes)
            entry.breaks = [BreakEntry(start: makeDate(hour: 12, minute: 0), end: makeDate(hour: 13, minute: 0))]
            context.insert(entry)
            try context.save()
        }

        try DataModel.migrateLegacyBreaks(in: openStore(url), userDefaults: userDefaults)
        let reopened = try openStore(url)
        try DataModel.migrateLegacyBreaks(in: reopened, userDefaults: userDefaults)
        let context = ModelContext(reopened)
        let entries = try context.fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.totalOnTheClock, 8 * 3_600)
        XCTAssertEqual(entries.first?.notes, notes)

        let csv = TimeEntryCsvExport(timeEntries: entries).convertToData()
        let formatter = ISO8601DateFormatter()
        let duration = try XCTUnwrap(Formatting.timeIntervalFormatter.string(from: 8 * 3_600))
        let lunch = try XCTUnwrap(Formatting.timeIntervalFormatter.string(from: 3_600))
        let row = "\(formatter.string(from: start)),\(formatter.string(from: end)),1,\(lunch),\(duration),\"Review, \"\"café\"\"\nFollow-up\"\n"
        XCTAssertTrue(String(decoding: csv, as: UTF8.self).hasSuffix("\n" + row))

        let json = try TimeEntryJsonExport(timeEntries: entries).convertToData()
        let exported = try JSONDecoder().decode([ExportedEntry].self, from: json)
        let entry = try XCTUnwrap(exported.first)
        XCTAssertEqual(entry.notes, notes)
        XCTAssertEqual(entry.start, start)
        XCTAssertEqual(entry.end, end)
        XCTAssertEqual(entry.breaks.count, 1)
        XCTAssertEqual(entry.breaks.first?.start, makeDate(hour: 12, minute: 0))
        XCTAssertEqual(entry.breaks.first?.end, makeDate(hour: 13, minute: 0))
    }

    func testUpgradeDuringBreakStopsAtSavedTimeAndOnlySavesOnce() throws {
        let url = try makeStoreURL()
        let start = makeDate(hour: 8, minute: 0)
        let pause = makeDate(hour: 12, minute: 5)
        userDefaults.clockInState = .clockedInTakingABreak
        userDefaults.set(start.rawValue, forKey: "ClockInDate")
        userDefaults.set(pause.rawValue, forKey: "BreakStart")
        userDefaults.breaks = [BreakEntry(start: makeDate(hour: 10, minute: 0), end: makeDate(hour: 10, minute: 15))]
        userDefaults.notes = "Morning"
        let legacyState = try XCTUnwrap(userDefaults.persistentDomain(forName: suiteName))

        try DataModel.migrateLegacyBreaks(in: openStore(url), userDefaults: userDefaults)
        XCTAssertEqual(userDefaults.clockInState, .clockedOut)
        XCTAssertNil(userDefaults.breakStart)
        XCTAssertNil(userDefaults.breaks)
        XCTAssertNil(userDefaults.clockInDate)
        XCTAssertNil(userDefaults.notes)

        // Simulate termination after the SwiftData save but before defaults were flushed.
        userDefaults.setPersistentDomain(legacyState, forName: suiteName)
        try DataModel.migrateLegacyBreaks(in: openStore(url), userDefaults: userDefaults)
        let reopened = try openStore(url)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        try DataModel.migrateLegacyBreaks(in: reopened, userDefaults: defaults)
        let snapshot = TimeClockActionService(userDefaults: defaults).loadSnapshot(now: makeDate(hour: 17, minute: 0))
        XCTAssertTrue(snapshot.canClockIn)
        XCTAssertEqual(snapshot.clockInDuration, 0)
        let context = ModelContext(reopened)
        let entries = try context.fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.totalOnTheClock, 230 * 60)
        let csv = TimeEntryCsvExport(timeEntries: entries).convertToData()
        let duration = try XCTUnwrap(Formatting.timeIntervalFormatter.string(from: 230 * 60))
        XCTAssertTrue(String(decoding: csv, as: UTF8.self).hasSuffix(",\(duration),\"Morning\"\n"))
        let json = try TimeEntryJsonExport(timeEntries: entries).convertToData()
        let exported = try JSONDecoder().decode([ExportedEntry].self, from: json)
        XCTAssertEqual(exported.first?.start, start)
        XCTAssertEqual(exported.first?.end, pause)
        XCTAssertEqual(exported.first?.notes, "Morning")
        XCTAssertEqual(exported.first?.breaks.count, 1)
    }

    func testUpgradeLeavesWorkingClockAndCompletedBreaksIntact() throws {
        userDefaults.clockInDate = makeDate(hour: 8, minute: 0)
        userDefaults.clockInState = .clockedInWorking
        userDefaults.breaks = [BreakEntry(start: makeDate(hour: 12, minute: 0), end: makeDate(hour: 13, minute: 0))]
        userDefaults.notes = "Afternoon"
        let container = Previewing.modelContainer
        try DataModel.migrateLegacyBreaks(in: container, userDefaults: userDefaults)
        let context = ModelContext(container)
        let service = makeService { entry in
            context.insert(entry)
            try context.save()
        }
        let end = makeDate(hour: 17, minute: 0)
        XCTAssertEqual(service.loadSnapshot(now: end).clockInDuration, 8 * 3_600)
        _ = try service.clockOut(at: end).get()
        let entries = try context.fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.totalOnTheClock, 8 * 3_600)
        XCTAssertEqual(entries.first?.notes, "Afternoon")
    }

    func testIncompleteBreakKeepsOriginalStateUntilUpgradeCanRetry() throws {
        let container = Previewing.modelContainer
        userDefaults.clockInDate = makeDate(hour: 8, minute: 0)
        userDefaults.clockInState = .clockedInTakingABreak
        userDefaults.notes = "Morning"
        XCTAssertThrowsError(try DataModel.migrateLegacyBreaks(in: container, userDefaults: userDefaults))
        XCTAssertEqual(userDefaults.clockInState, .clockedInTakingABreak)
        XCTAssertEqual(userDefaults.notes, "Morning")
        let context = ModelContext(container)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 0)

        userDefaults.breakStart = makeDate(hour: 12, minute: 0)
        userDefaults.set("invalid", forKey: "Breaks")
        XCTAssertThrowsError(try DataModel.migrateLegacyBreaks(in: container, userDefaults: userDefaults))
        XCTAssertEqual(userDefaults.string(forKey: "Breaks"), "invalid")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 0)

        userDefaults.breaks = nil
        try DataModel.migrateLegacyBreaks(in: container, userDefaults: userDefaults)
        XCTAssertEqual(try context.fetch(FetchDescriptor<TimeEntry>()).totalOnTheClock, 4 * 3_600)
    }

    func testUpgradeClosesLegacySessionEvenIfAnEarlierBuildAlreadyRanMigration() throws {
        let container = Previewing.modelContainer
        userDefaults.set(true, forKey: "HasMigratedLegacyBreaks")
        userDefaults.clockInState = .clockedInTakingABreak
        userDefaults.clockInDate = makeDate(hour: 8, minute: 0)
        userDefaults.breakStart = makeDate(hour: 12, minute: 0)
        XCTAssertEqual(makeService().loadSnapshot(now: makeDate(hour: 17, minute: 0)), .unavailable)

        try DataModel.migrateLegacyBreaks(in: container, userDefaults: userDefaults)
        XCTAssertEqual(userDefaults.clockInState, .clockedOut)
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<TimeEntry>()).totalOnTheClock, 4 * 3_600)
    }

    func testOnlyClockInAndClockOutAreWorkActions() {
        XCTAssertEqual(Set(WorkAction.allCases.map(\.rawValue)), ["clockIn", "clockOut"])
    }

    func testClockOutFailsWhenNotWorking() {
        userDefaults.clockInState = .clockedOut
        let service = makeService()

        let result = service.clockOut(at: makeDate(hour: 17, minute: 0), notes: nil)

        switch result {
        case .success:
            XCTFail("Expected clock out to fail when not working.")
        case let .failure(error):
            XCTAssertEqual(error, .notWorking)
        }
    }

    private struct ExportedEntry: Decodable {
        let start: Date
        let end: Date
        let notes: String
        let breaks: [BreakEntry]
    }

    private func makeStoreURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appending(path: "TimeKeen.store")
    }

    private func openStore(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: TimeEntry.self, BreakEntry.self, TimeCategory.self,
                           configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
    }

    private func makeService(persistClockOut: TimeClockActionService.ClockOutPersistence? = nil) -> TimeClockActionService {
        TimeClockActionService(userDefaults: userDefaults, persistClockOut: persistClockOut)
    }

    private func makeDate(hour: Int, minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: hour, minute: minute))!
    }
}
