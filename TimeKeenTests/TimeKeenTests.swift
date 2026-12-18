import AVFAudio
import CoreData
import XCTest
import SwiftData
import WatchConnectivity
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

    @MainActor
    func testClockChimesAreDistinctPlayableAndUseAmbientAudio() async throws {
        let start = try await ClockChime.player(for: .clockIn)
        let end = try await ClockChime.player(for: .clockOut)
        XCTAssertEqual(start.url?.lastPathComponent, "ClockIn.wav")
        XCTAssertEqual(end.url?.lastPathComponent, "ClockOut.wav")
        for player in [start, end] {
            XCTAssertGreaterThan(player.duration, 0)
            XCTAssertLessThan(player.duration, 1)
        }
        XCTAssertEqual(AVAudioSession.sharedInstance().category, .ambient)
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

    func testRoundingSwitchesAtMidpointIncludingSecondsAndHourRollover() {
        let service = makeService()
        let nextHour = makeDate(hour: 10, minute: 0)
        for interval in [1, 5, 10, 15] {
            userDefaults.minuteInterval = interval
            let midpoint = nextHour.addingTimeInterval(-TimeInterval(interval * 30))
            let lower = nextHour.addingTimeInterval(-TimeInterval(interval * 60))
            XCTAssertEqual(service.roundedDate(for: midpoint.addingTimeInterval(-1)), lower)
            XCTAssertEqual(service.roundedDate(for: midpoint), nextHour)
        }
    }

    func testPickerSuggestsTheRecordedBoundaryIncludingShortAndFutureSessions() {
        let midnight = makeDate(hour: 0, minute: 0)
        for minutes in [1, 5, 10, 15] {
            let step = TimeInterval(minutes * 60)
            let midpoint = midnight - step / 2
            func suggestion(_ now: Date, after start: Date? = nil) -> Date {
                ClockTimeChoice(now: now, start: start, revision: nil, minuteInterval: minutes).suggested
            }
            XCTAssertEqual(suggestion(midpoint - 1), midnight - step)
            XCTAssertEqual(suggestion(midpoint), midnight)
            XCTAssertEqual(suggestion(midpoint, after: midnight), midnight + step)
            XCTAssertEqual(suggestion(midpoint, after: midnight + step), midnight + 2 * step)
            XCTAssertEqual(suggestion(midpoint, after: midnight - step - 1), midnight)
        }
    }

    @MainActor
    func testConfirmationRecordsChosenTimesImmediatelyAndRejectsAStalePicker() throws {
        var saved: [TimeEntry] = []
        let clock = TimeClockManager(service: makeService { saved.append($0) })
        let now = makeDate(hour: 9, minute: 41)
        let future = makeDate(hour: 10, minute: 15)
        let start = try XCTUnwrap(clock.timeChoice(for: .clockIn, now: now))
        XCTAssertTrue(clock.snapshot.canClockIn)
        XCTAssertNil(clock.snapshot.lastTap)
        try clock.confirm(start, at: future, now: now)
        XCTAssertTrue(clock.snapshot.canClockOut)
        XCTAssertEqual(clock.clockInDuration, 0)
        XCTAssertEqual(clock.snapshot.clockInDate, future)
        XCTAssertEqual(clock.snapshot.lastTap, now)
        let stop = try XCTUnwrap(clock.timeChoice(for: .clockOut, now: now))
        XCTAssertThrowsError(try clock.confirm(stop, at: future, now: now + 1))
        XCTAssertTrue(saved.isEmpty)
        try clock.confirm(stop, at: stop.suggested, now: now + 2)
        XCTAssertTrue(clock.snapshot.canClockIn)
        XCTAssertEqual(saved.first?.end, future + 900)
        XCTAssertEqual(clock.snapshot.lastTap, now + 2)
        XCTAssertThrowsError(try clock.confirm(start, at: future, now: now + 3)) {
            XCTAssertEqual($0 as? TimeClockActionError, .sessionChanged)
        }
        XCTAssertEqual(saved.count, 1)
    }

    @MainActor
    func testOfflineWatchKeepsConfirmedTimesAcrossRestartAndRoundingChange() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context,
                                                  userDefaults: userDefaults, settings: userDefaults)
        userDefaults.minuteInterval = 5
        var watch = WatchClockMirror(userDefaults: userDefaults)
        let start = makeDate(hour: 9, minute: 5)
        let end = makeDate(hour: 10, minute: 10)
        watch.apply(phone.update(at: start))
        XCTAssertEqual(watch.minuteInterval, 5)
        let clockIn = WatchClockRequest.clockIn(start, confirmedAt: start + 1200)
        let clockOut = WatchClockRequest.clockOut(end, confirmedAt: end - 600)
        XCTAssertTrue(watch.enqueue(clockIn))
        XCTAssertEqual(watch.status, .working(start: start, deducted: 0))
        XCTAssertTrue(watch.enqueue(clockOut))
        watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertEqual(watch.status, .clockedOut(end: end))
        XCTAssertEqual(watch.queue.actions, [clockIn, clockOut])
        userDefaults.minuteInterval = 15
        watch.apply(phone.update(at: end))
        XCTAssertEqual(watch.progress(at: end)?.today, 65 * 60)
        let batch = watch.queue
        let reply = try await sendWatchRequest(.status, to: phone, queue: batch)
        watch.apply(reply.update)
        XCTAssertTrue(watch.queue.actions.isEmpty)
        _ = try await sendWatchRequest(.status, to: phone, queue: batch)
        XCTAssertEqual(clock.snapshot.lastTap, end - 600)
        let entries = try context.fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.map(\.start), [start])
        XCTAssertEqual(entries.map(\.end), [end])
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

    @MainActor
    func testRapidTapsDoNotReverseEitherActionOrDuplicateEntries() throws {
        var entries = [TimeEntry]()
        let manager = TimeClockManager(service: makeService { entries.append($0) })
        let now = makeDate(hour: 9, minute: 8)
        let start = try XCTUnwrap(manager.timeChoice(for: .clockIn, now: now))
        try manager.confirm(start, at: start.suggested, now: now)
        userDefaults.notes = "Review"
        XCTAssertThrowsError(try manager.confirm(start, at: start.suggested, now: now))
        XCTAssertTrue(manager.snapshot.canClockOut)
        XCTAssertTrue(entries.isEmpty)

        let stop = try XCTUnwrap(manager.timeChoice(for: .clockOut, now: now))
        try manager.confirm(stop, at: stop.suggested, now: now)
        XCTAssertThrowsError(try manager.confirm(stop, at: stop.suggested, now: now))
        XCTAssertThrowsError(try manager.confirm(start, at: start.suggested, now: now))
        XCTAssertTrue(manager.snapshot.canClockIn)
        XCTAssertNil(manager.error)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.notes, "Review")
        XCTAssertEqual(entries.first?.onTheClock, 15 * 60)
    }

    @MainActor
    func testBothWatchTapsUpdateComplicationAndSaveOneSessionAcrossPhoneRelaunch() async throws {
        let url = makeStoreURL()
        func openPhone() throws -> PhoneWatchConnectivityManager {
            let container = try openStore(url)
            let service = makeService { entry in
                let context = container.mainContext
                try context.transaction { context.insert(entry) }
            }
            return PhoneWatchConnectivityManager(clock: TimeClockManager(service: service), context: container.mainContext)
        }

        let watchSuite = suiteName + "-Watch"
        let watchDefaults = try XCTUnwrap(UserDefaults(suiteName: watchSuite))
        defer { watchDefaults.removePersistentDomain(forName: watchSuite) }
        let reader = try XCTUnwrap(UserDefaults(suiteName: watchSuite))
        var watch = WatchClockMirror(userDefaults: watchDefaults)
        let start = makeDate(hour: 9, minute: 0)
        let end = makeDate(hour: 9, minute: 15)

        let first = try await sendWatchRequest(.clockIn(makeDate(hour: 9, minute: 2)), to: openPhone())
        XCTAssertEqual(first.outcome, .confirmed)
        XCTAssertEqual(first.update.status, .working(start: start, deducted: 0))
        XCTAssertTrue(watch.apply(first.update))
        XCTAssertEqual(WatchClockMirror(userDefaults: reader).status?.isWorking, true)

        // A short session rounds both taps to the same time. The phone must
        // return the same one-interval end it saves, even after a cold start.
        let last = try await sendWatchRequest(.clockOut(makeDate(hour: 9, minute: 4)), to: openPhone())
        XCTAssertEqual(last.outcome, .confirmed)
        XCTAssertEqual(last.update.status, .clockedOut(end: end))
        XCTAssertTrue(watch.apply(last.update))
        XCTAssertEqual(WatchClockMirror(userDefaults: reader).status?.isWorking, false)

        let container = try openStore(url)
        let entries = try container.mainContext.fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.start, start)
        XCTAssertEqual(entries.first?.end, end)
    }

    @MainActor
    func testFixedWorkClockKeepsWatchUpdatesOrderedAndUsesTheRecordedWeek() async throws {
        let fixed = FakeDateProvider(hour: 14, minute: 34)
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults,
                                                  settings: userDefaults, dateProvider: fixed)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        watch.apply(phone.update())
        XCTAssertTrue(watch.enqueue(.clockIn(fixed.now)))
        let reply = try await sendWatchRequest(.status, to: phone, queue: watch.queue)
        watch.apply(reply.update)
        XCTAssertTrue(watch.queue.actions.isEmpty)
        XCTAssertEqual(clock.clockInDuration, 4 * 60)
        XCTAssertEqual(watch.progress(at: fixed.now)?.today, 4 * 60)

        _ = try clock.perform(.clockOut, at: fixed.now).get()
        watch.apply(phone.update())
        watch.apply(reply.update)
        XCTAssertEqual(watch.status?.isWorking, false)
        XCTAssertEqual(watch.progress(at: fixed.now)?.worked, 15 * 60)
        let saved = try XCTUnwrap(context.fetch(FetchDescriptor<TimeEntry>()).first)
        XCTAssertEqual(saved.start, fixed.now - 4 * 60)
        XCTAssertEqual(saved.end, fixed.now + 11 * 60)
    }

    @MainActor
    func testWatchProgressAfterPhoneAndWatchSessionsAndCorrection() async throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        userDefaults.timesheetSchedule = TimesheetSchedule(firstWeekday: calendar.component(.weekday, from: yesterday))
        userDefaults.weeklyTargetMinutes = 7 * 60 + 30
        userDefaults.minuteInterval = 10
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        context.insert(TimeEntry(from: yesterday - 3600, to: yesterday))
        context.insert(TimeEntry(from: yesterday + 3600, to: yesterday + 5 * 3600))
        try context.save()
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context,
                                                  userDefaults: userDefaults, settings: userDefaults)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        let start = today + 8 * 3600
        let end = start + 3 * 3600
        _ = try clock.perform(.clockIn, at: start + 60).get()
        watch.apply(phone.update())
        XCTAssertEqual(watch.progress(at: start + 1200)?.today, 1200)
        XCTAssertEqual(watch.progress(at: start + 1200)?.worked, 4 * 3600 + 1200)

        _ = try clock.perform(.clockOut, at: end - 60).get()
        let saved = phone.update()
        watch.apply(try XCTUnwrap(WatchClockUpdate.decode(saved.message)))
        XCTAssertEqual(watch.progress(at: end)?.today, 3 * 3600)
        XCTAssertEqual(watch.progress(at: end)?.worked, 7 * 3600)
        XCTAssertEqual(watch.progress(at: end)?.target, 450 * 60)
        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<TimeEntry>()).first { $0.start == start })
        try clock.editEnd(of: entry, from: end, to: end + 1800)
        watch.apply(phone.update())
        XCTAssertEqual(watch.progress(at: end + 1800)?.worked, 450 * 60)

        // A short offline session earns one interval before and after acknowledgement.
        let restart = end + 3600
        XCTAssertTrue(watch.enqueue(.clockIn(restart)))
        XCTAssertTrue(watch.enqueue(.clockOut(restart + 60)))
        watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertEqual(watch.progress(at: restart + 60)?.today, 220 * 60)
        XCTAssertEqual(watch.progress(at: restart + 60)?.worked, 460 * 60)
        let reply = try await sendWatchRequest(.status, to: phone, queue: watch.queue)
        watch.apply(reply.update)
        XCTAssertTrue(watch.queue.actions.isEmpty)
        watch.apply(saved)
        let reopened = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertEqual(reopened.progress(at: restart + 60)?.today, 220 * 60)
        XCTAssertEqual(reopened.progress(at: restart + 60)?.worked, 460 * 60)
    }

    @MainActor
    func testWatchRollsOverTheConfiguredWeekAndDayWithoutAnotherUpdate() throws {
        let monday = makeDate(hour: 0, minute: 0)
        userDefaults.timesheetSchedule = TimesheetSchedule(firstWeekday: 2)
        let service = makeService()
        _ = try service.clockIn(at: monday - 3600).get()
        userDefaults.breaks = [BreakEntry(start: monday - 900, end: monday + 900)]
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        context.insert(TimeEntry(from: monday - 7200, to: monday - 3600))
        try context.save()
        let phone = PhoneWatchConnectivityManager(clock: TimeClockManager(service: service), context: context,
                                                  userDefaults: userDefaults, settings: userDefaults)
        var watch = WatchClockMirror()
        watch.apply(phone.update(at: monday - 1800))
        XCTAssertEqual(watch.progress(at: monday - 1800)?.worked, 5400)
        XCTAssertEqual(watch.progress(at: monday + 3600)?.worked, 2700)
        XCTAssertEqual(watch.progress(at: monday + 3600)?.today, 2700)
        let tuesday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: monday))
        XCTAssertEqual(watch.progress(at: tuesday + 60)?.today, 60)
        XCTAssertEqual(watch.progress(at: tuesday + 60)?.worked, tuesday.timeIntervalSince(monday) - 900 + 60)
    }

    @MainActor
    func testOfflineWatchDaySurvivesRestartsAndSyncsInOrderWithPhoneRounding() async throws {
        userDefaults.minuteInterval = 10
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let service = makeService { entry in
            try context.transaction { context.insert(entry) }
        }
        func openPhone() -> PhoneWatchConnectivityManager {
            PhoneWatchConnectivityManager(clock: TimeClockManager(service: service), context: context, userDefaults: userDefaults)
        }

        let watchSuite = suiteName + "-Watch"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: watchSuite))
        defer { defaults.removePersistentDomain(forName: watchSuite) }
        func openWatch() -> WatchClockMirror {
            WatchClockMirror(userDefaults: UserDefaults(suiteName: watchSuite))
        }
        var watch = openWatch()
        let start = makeDate(hour: 8, minute: 5) + 12
        let end = makeDate(hour: 12, minute: 14) + 59
        XCTAssertTrue(watch.enqueue(.clockIn(start)))
        watch = openWatch()
        XCTAssertEqual(watch.status, .working(start: start, deducted: 0))
        watch.apply(openPhone().update())
        XCTAssertEqual(watch.status?.isWorking, true)
        XCTAssertTrue(watch.enqueue(.clockOut(end)))
        watch = openWatch()
        XCTAssertEqual(watch.status, .clockedOut(end: end))

        let restart = makeDate(hour: 13, minute: 7)
        let stop = restart + 20
        XCTAssertTrue(watch.enqueue(.clockIn(restart)))
        XCTAssertTrue(watch.enqueue(.clockOut(stop)))
        watch = openWatch()
        XCTAssertEqual(watch.queue.actions, [.clockIn(start), .clockOut(end), .clockIn(restart), .clockOut(stop)])
        XCTAssertTrue(try context.fetch(FetchDescriptor<TimeEntry>()).isEmpty)

        // Only the latest background context arrives. A live send of the same
        // queue after the phone restarts must return the same acknowledgement.
        let batch = watch.queue
        let phone = openPhone()
        await Task.detached {
            phone.session(.default, didReceiveApplicationContext: batch.message)
        }.value
        XCTAssertEqual(phone.update().receipt?.count, 4)
        let reply = try await sendWatchRequest(.status, to: openPhone(), queue: batch)
        XCTAssertEqual(reply.outcome, .refreshed)
        watch.apply(reply.update)
        XCTAssertTrue(openWatch().queue.actions.isEmpty)
        XCTAssertEqual(openWatch().status, .clockedOut(end: makeDate(hour: 13, minute: 20)))
        let entries = try context.fetch(FetchDescriptor<TimeEntry>(sortBy: [SortDescriptor(\.start)]))
        XCTAssertEqual(entries.map(\.start), [makeDate(hour: 8, minute: 10), makeDate(hour: 13, minute: 10)])
        XCTAssertEqual(entries.map(\.end), [makeDate(hour: 12, minute: 10), makeDate(hour: 13, minute: 20)])
    }

    @MainActor
    func testLegacyWatchRetriesCannotReopenWorkOrStopABackdatedSession() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults)
        let start = makeDate(hour: 9, minute: 0)
        let stop = makeDate(hour: 10, minute: 0)
        _ = try await sendWatchRequest(.clockIn(start), to: phone)
        _ = try await sendWatchRequest(.clockOut(stop), to: phone)
        let duplicate = try await sendWatchRequest(.clockIn(start), to: phone)
        XCTAssertEqual(duplicate.outcome, .failed(TimeClockActionError.sessionChanged.localizedDescription))

        var watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertTrue(watch.enqueue(.clockIn(stop + 900)))
        let next = try await sendWatchRequest(.status, to: phone, queue: watch.queue)
        XCTAssertEqual(next.outcome, .refreshed)
        try clock.editStart(from: stop + 900, to: stop, now: stop + 900)
        let delayed = try await sendWatchRequest(.clockOut(stop), to: phone)
        XCTAssertEqual(delayed.outcome, .failed(TimeClockActionError.sessionChanged.localizedDescription))
        XCTAssertTrue(clock.snapshot.canClockOut)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 1)
    }

    @MainActor
    func testForegroundRefreshAfterWatchClockInPreservesTheSession() async throws {
        let context = ModelContext(Previewing.modelContainer)
        var widgetReloads = 0
        var controlReloads = 0
        let service = TimeClockActionService(userDefaults: userDefaults, reloadWidgets: { widgetReloads += 1 })
        let clock = TimeClockManager(service: service) { controlReloads += 1 }
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults)
        let start = makeDate(hour: 9, minute: 0)
        _ = try await sendWatchRequest(.clockIn(start), to: phone)
        let saved = try ClockControlValue(snapshot: clock.snapshot)
        XCTAssertEqual(saved.action, .clockOut)
        XCTAssertEqual(controlReloads, 1)
        XCTAssertEqual(widgetReloads, 1)

        clock.appDidBecomeActive()

        XCTAssertEqual(controlReloads, 2)
        XCTAssertEqual(widgetReloads, 2)
        let current = service.loadSnapshot(now: start + 60)
        XCTAssertEqual(try ClockControlValue(snapshot: current), saved)
        XCTAssertEqual(current.clockInDate, start)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 0)
    }

    @MainActor
    func testClockControlReloadsOnlyTheFinalRevisionOfAnOfflineWatchSession() async throws {
        let context = ModelContext(Previewing.modelContainer)
        let service = makeService { entry in try context.transaction { context.insert(entry) } }
        let start = makeDate(hour: 9, minute: 0)
        let end = start + 3600
        var reloads: [ClockControlValue?] = []
        let clock = TimeClockManager(service: service) {
            reloads.append(try? ClockControlValue(snapshot: service.loadSnapshot(now: end)))
        }
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults)
        let before = try ClockControlValue(snapshot: clock.snapshot)
        var receipts: [WatchClockReceipt?] = []
        clock.didChange = { receipts.append(phone.update().receipt) }
        defer { clock.didChange = nil }
        var watch = WatchClockMirror(userDefaults: userDefaults)
        watch.apply(phone.update())
        XCTAssertTrue(watch.enqueue(.clockIn(start, confirmedAt: start)))
        XCTAssertTrue(watch.enqueue(.clockOut(end, confirmedAt: end)))
        let batch = watch.queue
        await Task.detached {
            phone.session(.default, didReceiveApplicationContext: batch.message)
        }.value

        let after = try ClockControlValue(snapshot: clock.snapshot)
        XCTAssertEqual(after.action, .clockIn)
        XCTAssertNotEqual(before.revision, after.revision)
        XCTAssertEqual(reloads, [after])
        let receipt = try XCTUnwrap(phone.update().receipt)
        XCTAssertEqual(receipt.count, 2)
        XCTAssertEqual(receipts, [receipt])
        _ = try await sendWatchRequest(.status, to: phone, queue: batch)
        XCTAssertEqual(receipts, [receipt, receipt])
        XCTAssertThrowsError(try clock.performControl(before, at: end + 60)) {
            XCTAssertEqual($0 as? TimeClockActionError, .staleControl)
        }
        XCTAssertEqual(reloads, [after])
        XCTAssertTrue(clock.snapshot.canClockIn)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 1)
    }

    @MainActor
    func testClockControlRejectsStaleTapsAfterWatchChangesAndRelaunch() async throws {
        let context = ModelContext(Previewing.modelContainer)
        let service = makeService { entry in try context.transaction { context.insert(entry) } }
        var reloads = 0
        let clock = TimeClockManager(service: service) { reloads += 1 }
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults)
        let start = makeDate(hour: 9, minute: 0)
        let originalStart = try ClockControlValue(snapshot: clock.snapshot)
        XCTAssertEqual(originalStart.action, .clockIn)
        _ = try await sendWatchRequest(.clockIn(start), to: phone)
        let originalStop = try ClockControlValue(snapshot: service.loadSnapshot(now: start))
        XCTAssertEqual(originalStop.action, .clockOut)
        _ = try await sendWatchRequest(.clockOut(start + 60), to: phone)
        let updatedStart = try ClockControlValue(snapshot: service.loadSnapshot(now: start + 60))
        XCTAssertEqual(reloads, 2)
        XCTAssertEqual(updatedStart.action, .clockIn)
        XCTAssertThrowsError(try clock.performControl(originalStart, at: start + 90)) {
            XCTAssertEqual($0 as? TimeClockActionError, .staleControl)
        }
        try clock.performControl(updatedStart, at: start + 120)
        XCTAssertEqual(reloads, 2)
        let relaunched = TimeClockManager(service: service)
        XCTAssertEqual(relaunched.snapshot.clockInDate, start)
        XCTAssertThrowsError(try relaunched.performControl(originalStop, at: start + 180)) {
            XCTAssertEqual($0 as? TimeClockActionError, .staleControl)
        }
        XCTAssertTrue(relaunched.snapshot.canClockOut)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 1)
    }

    @MainActor
    func testClockControlGuardsRapidTapsAndUnavailableData() throws {
        var entries: [TimeEntry] = []
        let service = makeService { entries.append($0) }
        let clock = TimeClockManager(service: service)
        let start = makeDate(hour: 9, minute: 8)
        let tap = ContinuousClock.now
        let clockIn = try ClockControlValue(snapshot: clock.snapshot)
        try clock.performControl(clockIn, at: start, tap: tap)
        let clockOut = try ClockControlValue(snapshot: clock.snapshot)
        XCTAssertThrowsError(try clock.performControl(clockIn, at: start + 1, tap: tap + .seconds(1)))
        XCTAssertThrowsError(try clock.performControl(clockOut, at: start + 0.1, tap: tap + .milliseconds(100)))
        XCTAssertThrowsError(try TimeClockManager(service: service).performControl(clockOut, at: start + 0.2))
        XCTAssertTrue(entries.isEmpty)
        try clock.performControl(clockOut, at: start + 2, tap: tap + .seconds(2))
        XCTAssertThrowsError(try clock.performControl(clockOut, at: start + 3, tap: tap + .seconds(3)))
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.start, makeDate(hour: 9, minute: 15))
        XCTAssertEqual(entries.first?.end, makeDate(hour: 9, minute: 30))
        XCTAssertThrowsError(try ClockControlValue(snapshot: .unavailable))
        XCTAssertThrowsError(try clock.performControl(.preview, at: start + 60))
    }

    @MainActor
    func testDelayedWatchStopCannotCloseAnotherSessionWithTheSameRoundedStart() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        let start = makeDate(hour: 9, minute: 0)
        _ = try clock.perform(.clockIn, at: start).get()
        watch.apply(phone.update())
        // The Watch still shows the first session when the user taps Stop.
        _ = try clock.perform(.clockOut, at: start + 60).get()
        _ = try clock.perform(.clockIn, at: start + 120).get()
        let stop = WatchClockRequest.clockOut(start + 180)
        XCTAssertTrue(watch.enqueue(stop))
        let reply = try await sendWatchRequest(stop, to: phone, queue: watch.queue)
        watch.apply(reply.update)
        XCTAssertEqual(reply.outcome, .failed(WatchClockReceipt.conflictMessage))
        XCTAssertEqual(watch.conflicts, [stop])
        XCTAssertEqual(watch.status, phone.update().status)
        XCTAssertEqual(userDefaults.actualClockInDate, start + 120)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 1)
    }

    @MainActor
    func testLostStopReplyAfterStartCorrectionKeepsOneEntryAndTheNextSession() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        func openPhone() -> PhoneWatchConnectivityManager {
            PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults)
        }
        let start = makeDate(hour: 9, minute: 0)
        let end = makeDate(hour: 12, minute: 0)
        _ = try clock.perform(.clockIn, at: start).get()
        var watch = WatchClockMirror(userDefaults: userDefaults)
        watch.apply(openPhone().update())
        XCTAssertTrue(watch.enqueue(.clockOut(end)))
        try clock.editStart(from: start, to: start - 900, now: end)

        let lost = try await sendWatchRequest(.clockOut(end), to: openPhone(), queue: watch.queue)
        XCTAssertEqual(lost.outcome, .confirmed)
        _ = try clock.perform(.clockIn, at: end + 3600).get()
        watch = WatchClockMirror(userDefaults: userDefaults)
        let retry = try await sendWatchRequest(.status, to: openPhone(), queue: watch.queue)
        watch.apply(retry.update)
        watch.apply(lost.update)
        XCTAssertTrue(watch.queue.actions.isEmpty)
        XCTAssertTrue(watch.conflicts.isEmpty)
        XCTAssertEqual(watch.status, .working(start: end + 3600, deducted: 0))
        let entries = try context.fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.map(\.start), [start - 900])
        XCTAssertEqual(entries.map(\.end), [end])
    }

    @MainActor
    func testLostWatchReplyAndDelayedStopAfterPhoneRestart() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let service = makeService { entry in
            try context.transaction { context.insert(entry) }
        }
        func phone() -> PhoneWatchConnectivityManager {
            PhoneWatchConnectivityManager(clock: TimeClockManager(service: service), context: context, userDefaults: userDefaults)
        }
        var watch = WatchClockMirror(userDefaults: userDefaults)
        let start = makeDate(hour: 9, minute: 0)
        XCTAssertTrue(watch.enqueue(.clockIn(start)))
        let first = watch.queue
        // The phone accepted the start but the Watch missed its receipt.
        _ = try await sendWatchRequest(.clockIn(start), to: phone(), queue: first)
        _ = try service.clockOut(at: start + 60).get()
        _ = try service.clockIn(at: start + 120).get()
        let stop = WatchClockRequest.clockOut(start + 180)
        XCTAssertTrue(watch.enqueue(stop))
        let both = watch.queue
        let reply = try await sendWatchRequest(.status, to: phone(), queue: both)
        watch.apply(reply.update)
        XCTAssertEqual(watch.conflicts, [stop])
        XCTAssertTrue(watch.queue.actions.isEmpty)
        let retry = try await sendWatchRequest(.status, to: phone(), queue: first)
        watch.apply(retry.update)
        watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertEqual(watch.conflicts, [stop])
        XCTAssertEqual(userDefaults.actualClockInDate, start + 120)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 1)
    }

    @MainActor
    func testConflictingOfflineWatchDayDoesNotReplayWhenPhoneClocksOut() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        watch.apply(phone.update())
        let start = makeDate(hour: 9, minute: 0)
        let end = makeDate(hour: 12, minute: 0)
        XCTAssertTrue(watch.enqueue(.clockIn(start)))
        XCTAssertTrue(watch.enqueue(.clockOut(end)))
        let batch = watch.queue
        _ = try clock.perform(.clockIn, at: start).get()
        let conflict = try await sendWatchRequest(.status, to: phone, queue: batch)
        watch.apply(conflict.update)
        XCTAssertEqual(watch.conflicts, batch.actions)
        XCTAssertNotEqual(watch.queue.id, batch.id)
        _ = try clock.perform(.clockOut, at: end).get()
        let retry = try await sendWatchRequest(.status, to: phone, queue: batch)
        watch.apply(retry.update)
        XCTAssertEqual(watch.conflicts, batch.actions)
        XCTAssertTrue(watch.queue.actions.isEmpty)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 1)

        // New work can sync independently. Reviewing the earlier conflict
        // must not discard a new tap or allow an old context to run again.
        let next = WatchClockRequest.clockIn(end + 3600)
        XCTAssertTrue(watch.enqueue(next))
        watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertEqual(watch.conflicts, batch.actions)
        watch.discardConflicts()
        watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertTrue(watch.conflicts.isEmpty)
        XCTAssertEqual(watch.queue.actions, [next])
        let delayed = try await sendWatchRequest(.status, to: phone, queue: batch)
        watch.apply(delayed.update)
        XCTAssertTrue(watch.conflicts.isEmpty)
        XCTAssertEqual(watch.queue.actions, [next])
        let accepted = try await sendWatchRequest(next, to: phone, queue: watch.queue)
        watch.apply(accepted.update)
        XCTAssertEqual(accepted.outcome, .confirmed)
        XCTAssertTrue(watch.queue.actions.isEmpty)
        XCTAssertEqual(userDefaults.actualClockInDate, end + 3600)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 1)
    }

    @MainActor
    func testLiveWatchTapNeedsAMatchingReceiptAndKeepsUnsavedStop() async throws {
        let container = try openStore(makeStoreURL())
        let clock = TimeClockManager(service: makeService())
        let phone = PhoneWatchConnectivityManager(clock: clock, context: container.mainContext, userDefaults: userDefaults)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        let start = WatchClockRequest.clockIn(makeDate(hour: 11, minute: 8))
        XCTAssertTrue(watch.enqueue(start))
        var unrelated = phone.update()
        unrelated.receipt = WatchClockReceipt(id: UUID(), count: 1)
        watch.apply(unrelated)
        XCTAssertEqual(watch.queue.actions, [start])

        let reply = try await sendWatchRequest(start, to: phone, queue: watch.queue)
        XCTAssertEqual(reply.outcome, .confirmed)
        watch.apply(reply.update)
        XCTAssertTrue(watch.queue.actions.isEmpty)
        XCTAssertEqual(watch.status, .working(start: makeDate(hour: 11, minute: 15), deducted: 0))

        let stop = WatchClockRequest.clockOut(makeDate(hour: 12, minute: 0))
        XCTAssertTrue(watch.enqueue(stop))
        let rejection = try await sendWatchRequest(stop, to: phone, queue: watch.queue)
        XCTAssertEqual(rejection.outcome, .failed(TimeClockActionError.persistenceUnavailable.localizedDescription))
        watch.apply(rejection.update)
        let restarted = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertEqual(restarted.queue.actions, [stop])
        XCTAssertEqual(restarted.syncError, TimeClockActionError.persistenceUnavailable.localizedDescription)
        XCTAssertTrue(restarted.conflicts.isEmpty)
    }

    @MainActor
    func testWatchKeepsUnsavedStopAndRetriesOnlyThePendingTap() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        var controlActions: [WorkAction?] = []
        func phone(_ service: TimeClockActionService) -> PhoneWatchConnectivityManager {
            let clock = TimeClockManager(service: service) {
                let snapshot = service.loadSnapshot(now: .now)
                controlActions.append(try? ClockControlValue(snapshot: snapshot).action)
            }
            return PhoneWatchConnectivityManager(clock: clock, context: context, userDefaults: userDefaults)
        }
        let start = makeDate(hour: 9, minute: 2)
        let end = makeDate(hour: 10, minute: 9)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertTrue(watch.enqueue(.clockIn(start)))
        XCTAssertTrue(watch.enqueue(.clockOut(end)))
        let failure = try await sendWatchRequest(.status, to: phone(makeService()), queue: watch.queue)
        XCTAssertEqual(controlActions, [.clockOut])
        watch.apply(failure.update)
        watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertEqual(watch.syncError, TimeClockActionError.persistenceUnavailable.localizedDescription)
        XCTAssertEqual(watch.queue.actions, [.clockOut(end)])
        XCTAssertEqual(watch.status, .clockedOut(end: end))
        XCTAssertEqual(userDefaults.actualClockInDate, start)

        let service = makeService { entry in
            try context.transaction { context.insert(entry) }
        }
        let success = try await sendWatchRequest(.status, to: phone(service), queue: watch.queue)
        XCTAssertEqual(controlActions, [.clockOut, .clockIn])
        watch.apply(success.update)
        XCTAssertTrue(watch.queue.actions.isEmpty)
        XCTAssertNil(watch.syncError)
        XCTAssertEqual(watch.status, .clockedOut(end: makeDate(hour: 10, minute: 15)))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TimeEntry>()), 1)
    }

    @MainActor
    func testClockInOnWatchThenClockOutOnPhoneSavesOneMatchingSession() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        userDefaults.minuteInterval = 5
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context)
        var watch = WatchClockMirror()
        clock.didChange = { watch.apply(phone.update()) }
        defer { clock.didChange = nil }

        let request = WatchClockRequest.clockIn(makeDate(hour: 8, minute: 4))
        let reply = try await sendWatchRequest(request, to: phone)
        XCTAssertEqual(reply.outcome, .confirmed)
        watch.apply(reply.update)
        let start = makeDate(hour: 8, minute: 5)
        XCTAssertEqual(watch.status, .working(start: start, deducted: 0))
        XCTAssertEqual(clock.snapshot.clockInDate, start)

        // A duplicate tap gets the desired status but must not signal success.
        let duplicate = try await sendWatchRequest(request, to: phone)
        XCTAssertEqual(duplicate.update.status, watch.status)
        XCTAssertEqual(duplicate.outcome, .failed(TimeClockActionError.alreadyClockedIn.localizedDescription))

        userDefaults.notes = "Planning"
        let now = makeDate(hour: 12, minute: 2)
        let choice = try XCTUnwrap(clock.timeChoice(for: .clockOut, now: now))
        try clock.confirm(choice, at: choice.suggested, now: now)
        let entries = try ModelContext(container).fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.count, 1)
        let entry = try XCTUnwrap(entries.first)
        XCTAssertEqual(entry.start, start)
        XCTAssertEqual(entry.end, makeDate(hour: 12, minute: 0))
        XCTAssertEqual(entry.notes, "Planning")
        XCTAssertEqual(watch.status, .clockedOut(end: entry.end))
        XCTAssertTrue(clock.snapshot.canClockIn)

        // A delayed running context must not undo a newer clock-out.
        watch.apply(reply.update)
        XCTAssertEqual(watch.status, .clockedOut(end: entry.end))
    }

    @MainActor
    func testClockInOnPhoneThenClockOutOnWatchUsesCorrectedStart() async throws {
        let container = try openStore(makeStoreURL())
        let context = container.mainContext
        let clock = TimeClockManager(service: makeService { entry in
            try context.transaction { context.insert(entry) }
        })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: context)
        var watch = WatchClockMirror()
        clock.didChange = { watch.apply(phone.update()) }
        defer { clock.didChange = nil }

        let tap = makeDate(hour: 9, minute: 12)
        let choice = try XCTUnwrap(clock.timeChoice(for: .clockIn, now: tap))
        try clock.confirm(choice, at: choice.suggested, now: tap)
        let original = makeDate(hour: 9, minute: 15)
        XCTAssertEqual(watch.status, .working(start: original, deducted: 0))
        let start = makeDate(hour: 9, minute: 0)
        try clock.editStart(from: original, to: start, now: tap)
        XCTAssertEqual(watch.status, .working(start: start, deducted: 0))
        let current = try await sendWatchRequest(.status, to: phone)
        XCTAssertEqual(current.outcome, .refreshed)
        XCTAssertEqual(current.update.status, watch.status)
        userDefaults.notes = "Review"

        let request = WatchClockRequest.clockOut(makeDate(hour: 9, minute: 19))
        let reply = try await sendWatchRequest(request, to: phone)
        XCTAssertEqual(reply.outcome, .confirmed)
        watch.apply(reply.update)
        XCTAssertTrue(clock.snapshot.canClockIn)
        let duplicate = try await sendWatchRequest(request, to: phone)
        XCTAssertEqual(duplicate.outcome, .failed(TimeClockActionError.notWorking.localizedDescription))
        let entries = try context.fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.count, 1)
        let entry = try XCTUnwrap(entries.first)
        XCTAssertEqual(entry.start, start)
        XCTAssertEqual(entry.end, makeDate(hour: 9, minute: 15))
        XCTAssertEqual(entry.notes, "Review")
        XCTAssertEqual(watch.status, .clockedOut(end: entry.end))

        let end = makeDate(hour: 9, minute: 30)
        try clock.editEnd(of: entry, from: entry.end, to: end)
        XCTAssertEqual(watch.status, .clockedOut(end: end))
    }

    func testComplicationReflectsConfirmedChangesAcrossWatchRelaunches() throws {
        let start = makeDate(hour: 9, minute: 0)
        let working = WatchClockUpdate(status: .working(start: start, deducted: 0), capturedAt: start)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertNil(watch.status?.isWorking)
        XCTAssertTrue(watch.apply(working))

        // The complication reads its own copy of the shared clock each time.
        let reader = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        XCTAssertEqual(WatchClockMirror(userDefaults: reader).status?.isWorking, true)
        let corrected = WatchClockUpdate(status: .working(start: start - 900, deducted: 0), capturedAt: start + 60)
        XCTAssertFalse(watch.apply(corrected))
        XCTAssertEqual(WatchClockMirror(userDefaults: reader).status, corrected.status)

        let stop = WatchClockUpdate(status: .clockedOut(end: start + 900), capturedAt: start + 600)
        XCTAssertTrue(watch.apply(stop))
        var relaunched = WatchClockMirror(userDefaults: reader)
        XCTAssertFalse(relaunched.apply(working))
        XCTAssertFalse(relaunched.apply(stop))
        XCTAssertEqual(WatchClockMirror(userDefaults: userDefaults).status?.isWorking, false)
        XCTAssertTrue(relaunched.apply(WatchClockUpdate(status: .unavailable, capturedAt: start + 700)))
        XCTAssertNil(WatchClockMirror(userDefaults: userDefaults).status?.isWorking)
    }

    @MainActor
    func testFailedWatchClockOutReturnsTheRunningClock() async throws {
        let container = try openStore(makeStoreURL())
        let clock = TimeClockManager(service: makeService { _ in throw CocoaError(.fileWriteUnknown) })
        let phone = PhoneWatchConnectivityManager(clock: clock, context: container.mainContext)
        let start = makeDate(hour: 9, minute: 0)
        let choice = try XCTUnwrap(clock.timeChoice(for: .clockIn, now: start))
        try clock.confirm(choice, at: choice.suggested, now: start)
        let reply = try await sendWatchRequest(.clockOut(makeDate(hour: 10, minute: 0)), to: phone)
        XCTAssertEqual(reply.outcome, .failed(TimeClockActionError.persistenceUnavailable.localizedDescription))
        XCTAssertEqual(reply.update.status, .working(start: start, deducted: 0))
        XCTAssertTrue(clock.snapshot.canClockOut)
        XCTAssertNil(WatchClockRequest(message: ["action": "clockOut"]))
        XCTAssertNil(WatchClockRequest(message: ["action": "clockIn", "timestamp": Double.nan]))
        XCTAssertNil(WatchClockUpdate.decode(["clock": Data()]))
    }

    func testInvalidWatchRepliesCannotConfirmATap() {
        let now = makeDate(hour: 9, minute: 0)
        let request = WatchClockRequest.clockIn(now)
        var reply = WatchClockUpdate(status: .clockedOut(end: nil), capturedAt: now).message
        XCTAssertNil(WatchClockReply(reply, for: request))
        reply["success"] = true
        XCTAssertEqual(WatchClockReply(reply, for: request)?.outcome, .failed(nil))
        reply["clock"] = Data()
        XCTAssertNil(WatchClockReply(reply, for: request))
    }

    func testSameRoundedTimeCountsOneConfiguredIntervalAcrossEntryPoints() throws {
        for interval in [1, 5, 10, 15] {
            userDefaults.minuteInterval = interval
            let start = makeDate(hour: 9, minute: 0)
            let tap = start.addingTimeInterval(-20)
            let stop = start.addingTimeInterval(-10)
            var entries = [TimeEntry]()
            let service = makeService { entries.append($0) }

            _ = try service.clockInNow(now: tap).get()
            let result = try makeService { entries.append($0) }.clockOut(at: stop).get()
            _ = try service.clockIn(at: tap).get()
            let other = try service.clockOutNow(now: stop).get()

            XCTAssertEqual(entries.count, 2)
            XCTAssertEqual(result.effectiveDate, other.effectiveDate)
            for entry in entries {
                XCTAssertEqual(entry.start, start)
                XCTAssertEqual(entry.end, start.addingTimeInterval(TimeInterval(interval * 60)))
                XCTAssertEqual(entry.onTheClock, TimeInterval(interval * 60))
            }
        }
    }

    func testEarlierClockOutAndFailedSaveKeepSessionForRetry() throws {
        let start = makeDate(hour: 9, minute: 8)
        _ = try makeService().clockIn(at: start).get()
        userDefaults.notes = "Design"
        var attempts = 0
        let service = makeService { _ in
            attempts += 1
            throw CocoaError(.fileWriteUnknown)
        }

        for date in [makeDate(hour: 8, minute: 30), start.addingTimeInterval(-1)] {
            XCTAssertThrowsError(try service.clockOut(at: date).get()) {
                XCTAssertEqual($0 as? TimeClockActionError, .invalidClockOutDate)
            }
        }
        XCTAssertEqual(attempts, 0)
        let end = makeDate(hour: 9, minute: 11)
        XCTAssertThrowsError(try service.clockOut(at: end).get()) {
            XCTAssertEqual($0 as? TimeClockActionError, .persistenceUnavailable)
        }
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(userDefaults.clockInState, .clockedInWorking)
        XCTAssertEqual(userDefaults.actualClockInDate, start)
        XCTAssertEqual(userDefaults.notes, "Design")
        var entries = [TimeEntry]()
        _ = try makeService { entries.append($0) }.clockOut(at: end).get()
        XCTAssertEqual(entries.first?.notes, "Design")
        XCTAssertEqual(entries.first?.end, makeDate(hour: 9, minute: 30))
        XCTAssertNil(userDefaults.actualClockInDate)
        XCTAssertNil(userDefaults.clockInDate)
        XCTAssertNil(userDefaults.notes)
    }

    func testEditRunningStartPreservesNotesAndLegacyDeductions() throws {
        let now = makeDate(hour: 12, minute: 30)
        let original = makeDate(hour: 9, minute: 0)
        var entries = [TimeEntry]()
        let service = makeService { entries.append($0) }
        _ = try service.clockIn(at: original).get()
        userDefaults.notes = "Planning"
        userDefaults.breaks = [BreakEntry(start: makeDate(hour: 10, minute: 0), end: makeDate(hour: 10, minute: 15))]

        XCTAssertThrowsError(try service.editStart(from: original, to: now, now: now).get())
        XCTAssertEqual(userDefaults.clockInDate, original)
        try service.editStart(from: original, to: makeDate(hour: 8, minute: 17), now: now).get()
        XCTAssertThrowsError(try service.editStart(from: original, to: original, now: now).get())
        _ = try service.clockOut(at: now).get()
        XCTAssertEqual(entries.first?.start, makeDate(hour: 8, minute: 15))
        XCTAssertEqual(entries.first?.notes, "Planning")
        XCTAssertEqual(entries.totalOnTheClock, 4 * 3600)
    }

    func testLateTapsCanBeCorrectedOnTheClockAcrossRelaunches() throws {
        let url = makeStoreURL()
        let actualStart = makeDate(hour: 6, minute: 0)
        let tappedStart = makeDate(hour: 7, minute: 0)
        let actualEnd = makeDate(hour: 14, minute: 0)
        let tappedEnd = makeDate(hour: 15, minute: 0)
        do {
            let context = ModelContext(try openStore(url))
            let service = makeService { entry in
                context.insert(entry)
                try context.save()
            }
            _ = try service.clockIn(at: tappedStart).get()
            userDefaults.notes = "Early shift"
            try service.editStart(from: tappedStart, to: actualStart, now: tappedStart).get()
            XCTAssertEqual(service.loadSnapshot(now: tappedStart).clockInDuration, 3600)
            _ = try service.clockOut(at: tappedEnd).get()
        }

        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        var reloads = 0
        let service = TimeClockActionService(userDefaults: defaults, reloadWidgets: { reloads += 1 })
        let tomorrow = tappedEnd.addingTimeInterval(86400)
        let id = try XCTUnwrap(service.loadSnapshot(now: tomorrow).lastClockOutID)
        do {
            let context = ModelContext(try openStore(url))
            let matching = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.persistentModelID == id })
            let entry = try XCTUnwrap(try context.fetch(matching).first)
            try service.editEnd(of: entry, from: tappedEnd, to: actualEnd.addingTimeInterval(60))
            XCTAssertEqual(reloads, 1)
            XCTAssertTrue(service.loadSnapshot(now: tomorrow).canClockIn)
            XCTAssertEqual(service.loadSnapshot(now: tomorrow).lastClockOutID, id)
            XCTAssertThrowsError(try service.editEnd(of: entry, from: tappedEnd, to: tappedEnd))
        }

        let entries = try ModelContext(openStore(url)).fetch(FetchDescriptor<TimeEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.start, actualStart)
        XCTAssertEqual(entries.first?.end, actualEnd)
        XCTAssertEqual(entries.first?.notes, "Early shift")
        XCTAssertEqual(entries.totalOnTheClock, 8 * 3600)
        _ = try service.clockIn(at: tomorrow).get()
        XCTAssertNil(defaults.lastClockOutID)
    }

    func testEndCorrectionCannotChangeAnotherEntryOrRemoveLegacyDeductions() throws {
        let context = ModelContext(Previewing.modelContainer)
        let service = makeService { entry in
            context.insert(entry)
            try context.save()
        }
        let start = makeDate(hour: 8, minute: 0)
        let original = makeDate(hour: 17, minute: 0)
        let other = TimeEntry(from: start, to: original)
        context.insert(other)
        _ = try service.clockIn(at: start).get()
        userDefaults.breaks = [BreakEntry(start: makeDate(hour: 12, minute: 0), end: makeDate(hour: 13, minute: 0))]
        _ = try service.clockOut(at: original).get()

        let entries = try context.fetch(FetchDescriptor<TimeEntry>())
        let last = try XCTUnwrap(entries.first { $0.persistentModelID == userDefaults.lastClockOutID })
        let corrected = makeDate(hour: 16, minute: 0)
        XCTAssertThrowsError(try service.editEnd(of: other, from: original, to: corrected))
        XCTAssertThrowsError(try service.editEnd(of: last, from: original, to: start))
        XCTAssertThrowsError(try service.editEnd(of: last, from: original, to: makeDate(hour: 12, minute: 30)))
        XCTAssertEqual(last.end, original)
        try service.editEnd(of: last, from: original, to: corrected)
        XCTAssertEqual(last.onTheClock, 7 * 3600)
        XCTAssertEqual(other.end, original)
        context.delete(last)
        XCTAssertThrowsError(try service.editEnd(of: last, from: corrected, to: original))
    }

    @MainActor
    func testWidgetReloadsAfterPhoneAndWatchSessionsAndPhoneCorrections() async throws {
        let monday = makeDate(hour: 0, minute: 0)
        let start = monday + 8 * 3600
        let noon = monday + 12 * 3600
        let end = monday + 17 * 3600
        userDefaults.timesheetSchedule = TimesheetSchedule(frequency: .Monthly, firstWeekday: 2)
        userDefaults.weeklyTargetMinutes = 450
        let url = makeStoreURL()
        let context = ModelContext(try openStore(url))
        context.insert(TimeEntry(from: monday - 7200, to: monday))
        try context.save()

        // Read through a separate container at the instant a refresh is requested.
        let widgetStore = try openStore(url)
        let settings = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        var reloads: [WeeklyWidgetEntry] = []
        let service = TimeClockActionService(userDefaults: userDefaults, persistClockOut: { entry in
            try context.transaction { context.insert(entry) }
        }, reloadWidgets: {
            do {
                let timeline = try WeeklyWidgetEntry.timeline(at: end, container: widgetStore, defaults: settings)
                reloads.append(try XCTUnwrap(timeline.first))
            } catch {
                XCTFail("Widget failed to read the shared store: \(error)")
            }
        })
        let clock = TimeClockManager(service: service)
        _ = try clock.perform(.clockIn, at: start + 900).get()
        XCTAssertEqual(reloads.last?.weekTimerStart, start + 900)
        try clock.editStart(from: start + 900, to: start, now: noon)
        XCTAssertEqual(reloads.last?.weekTimerStart, start)
        _ = try clock.perform(.clockOut, at: noon).get()
        XCTAssertNil(reloads.last?.sessionStart)
        XCTAssertEqual(reloads.last?.progress?.worked, 4 * 3600)

        let phone = PhoneWatchConnectivityManager(clock: clock, context: context,
                                                  userDefaults: userDefaults, settings: userDefaults)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        watch.apply(phone.update(at: noon))
        XCTAssertTrue(watch.enqueue(.clockIn(noon + 3600 + 60)))
        XCTAssertTrue(watch.enqueue(.clockOut(end - 60)))
        _ = try await sendWatchRequest(.status, to: phone, queue: watch.queue)
        XCTAssertEqual(reloads.count, 5)
        XCTAssertNil(reloads.last?.weekTimerStart)
        XCTAssertEqual(reloads.last?.progress?.worked, 8 * 3600)
        XCTAssertEqual(reloads.last?.progress?.overTarget, 1800)

        let entries = try context.fetch(FetchDescriptor<TimeEntry>(sortBy: [SortDescriptor(\.end)]))
        let last = try XCTUnwrap(entries.last)
        try clock.editEnd(of: last, from: end, to: end - 1800)
        XCTAssertEqual(reloads.last?.progress?.worked, 450 * 60)
        last.start += 900
        clock.saveTimesheetChanges(in: context)
        XCTAssertEqual(reloads.last?.progress?.remaining, 900)
        userDefaults.weeklyTargetMinutes = 480
        clock.timesheetDidChange()
        XCTAssertEqual(reloads.last?.progress?.remaining, 2700)
        context.delete(last)
        clock.saveTimesheetChanges(in: context)
        XCTAssertEqual(reloads.last?.progress?.worked, 4 * 3600)
    }

    func testWidgetWaitsForRoundedStartAndResetsAtConfiguredWeekBoundary() throws {
        let monday = makeDate(hour: 0, minute: 0)
        let tuesday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: monday))
        userDefaults.timesheetSchedule = TimesheetSchedule(frequency: .Monthly, firstWeekday: 3)
        let container = try openStore(makeStoreURL())
        let context = ModelContext(container)
        context.insert(TimeEntry(from: monday, to: monday + 3600))
        try context.save()
        let tap = tuesday - 20 * 60
        let start = try makeService().clockIn(at: tap).get().effectiveDate
        let timeline = try WeeklyWidgetEntry.timeline(at: tap, container: container, defaults: userDefaults)
        XCTAssertEqual(timeline.map(\.date), [tap, start, tuesday])
        XCTAssertNil(timeline.first?.weekTimerStart)
        XCTAssertEqual(timeline.first?.progress?.worked, 3600)
        XCTAssertEqual(timeline.first { $0.date == start }?.weekTimerStart, start - 3600)
        XCTAssertEqual(timeline.last?.progress?.worked, 0)
        XCTAssertEqual(timeline.last?.weekTimerStart, tuesday)
        XCTAssertEqual(timeline.last?.sessionStart, start)

        let fresh = try WeeklyWidgetEntry.timeline(at: tuesday + 600, container: container, defaults: userDefaults)
        XCTAssertEqual(fresh.first?.progress?.worked, 600)
        XCTAssertEqual(fresh.first?.weekTimerStart, tuesday)
    }

    func testFirstLaunchAndRoundedFutureStartShowZeroProgressUntilWorkBegins() throws {
        let service = makeService()
        let now = makeDate(hour: 9, minute: 41)
        func progress(at date: Date) -> WeeklyProgress {
            WeeklyProgress(containing: date, entries: [], targetMinutes: userDefaults.weeklyTargetMinutes,
                           clock: service.loadSnapshot(now: date))
        }

        let empty = progress(at: now)
        XCTAssertEqual(empty.today, 0)
        XCTAssertEqual(empty.worked, 0)
        XCTAssertEqual(empty.remaining, 40 * 3600)
        XCTAssertEqual(empty.overTarget, 0)

        let start = try service.clockIn(at: now).get().effectiveDate
        XCTAssertGreaterThan(start, now)
        XCTAssertEqual(progress(at: now).today, 0)
        XCTAssertEqual(progress(at: now).remaining, empty.remaining)
        XCTAssertEqual(progress(at: start + 60).today, 60)
        XCTAssertEqual(progress(at: start + 60).remaining, empty.remaining - 60)
    }

    func testProgressCountsRunningSessionOnceAcrossCorrectionsAndClockOut() throws {
        var entries = [TimeEntry]()
        let service = makeService { entries.append($0) }
        let now = makeDate(hour: 17, minute: 0)
        func progress() -> WeeklyProgress {
            WeeklyProgress(containing: now, entries: entries, targetMinutes: 8 * 60,
                           clock: service.loadSnapshot(now: now))
        }
        _ = try service.clockIn(at: makeDate(hour: 8, minute: 0)).get()
        _ = try service.clockOut(at: makeDate(hour: 12, minute: 0)).get()
        let start = try service.clockIn(at: makeDate(hour: 13, minute: 0)).get().effectiveDate
        XCTAssertEqual(progress().today, 8 * 3600)
        XCTAssertEqual(progress().remaining, 0)
        XCTAssertEqual(progress().overTarget, 0)

        try service.editStart(from: start, to: start - 900, now: now).get()
        let running = progress()
        XCTAssertEqual(running.today, 8 * 3600 + 900)
        XCTAssertEqual(running.overTarget, 900)
        _ = try service.clockOut(at: now).get()
        XCTAssertEqual(progress().today, running.today)
        XCTAssertEqual(progress().worked, running.worked)
    }

    func testWeeklyFetchIncludesOvernightWorkButExcludesAdjacentSessions() throws {
        let context = ModelContext(Previewing.modelContainer)
        let now = makeDate(hour: 9, minute: 0)
        let week = try XCTUnwrap(Calendar.current.dateInterval(of: .weekOfYear, for: now))
        context.insert(TimeEntry(from: week.start - 7200, to: week.start))
        context.insert(TimeEntry(from: week.start - 3600, to: week.start + 1800))
        context.insert(TimeEntry(from: week.end, to: week.end + 3600))
        try context.save()

        let entries = try context.fetch(FetchDescriptor<TimeEntry>(predicate: TimeEntry.overlapping(week)))
        XCTAssertEqual(entries.count, 1)
        let progress = WeeklyProgress(containing: week.start + 3600, entries: entries, targetMinutes: 60)
        XCTAssertEqual(progress.today, 1800)
        XCTAssertEqual(progress.remaining, 1800)
    }

    func testSundayPeriodEndKeepsSundayWithPriorMondayOnSundayFirstDevice() throws {
        var device = Calendar.current
        device.firstWeekday = 1
        let monday = try XCTUnwrap(device.date(from: DateComponents(year: 2026, month: 12, day: 7)))
        let sunday = try XCTUnwrap(device.date(byAdding: .day, value: 6, to: monday))
        let nextMonday = try XCTUnwrap(device.date(byAdding: .day, value: 7, to: monday))
        let periodEnd = try XCTUnwrap(device.date(from: DateComponents(year: 2024, month: 7, day: 21)))
        let calendar = PayPeriodSchedule.Weekly.workWeekCalendar(periodEnd: periodEnd, calendar: device)
        let entries = [
            TimeEntry(from: monday, to: monday + 8 * 3600),
            TimeEntry(from: sunday, to: sunday + 3600),
            TimeEntry(from: nextMonday, to: nextMonday + 1800)
        ]

        let previous = WeeklyProgress(containing: nextMonday - 1, entries: entries, targetMinutes: 600, calendar: calendar)
        let current = WeeklyProgress(containing: nextMonday, entries: entries, targetMinutes: 600, calendar: calendar)
        XCTAssertEqual(previous.week.start, monday)
        XCTAssertEqual(previous.week.end, nextMonday)
        XCTAssertEqual(previous.today, 3600)
        XCTAssertEqual(previous.worked, 9 * 3600)
        XCTAssertEqual(previous.remaining, 3600)
        XCTAssertEqual(current.week.start, nextMonday)
        XCTAssertEqual(current.worked, 1800)
        userDefaults.endOfLastPayPeriod = periodEnd
        XCTAssertEqual(userDefaults.timesheetSchedule.range(containing: sunday), monday...(nextMonday - 1))
    }

    func testDailyTotalsMatchMondayThroughSundayClockIncludingOvernightAndRunningWork() throws {
        var device = Calendar(identifier: .gregorian)
        device.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        device.firstWeekday = 1
        let schedule = TimesheetSchedule(firstWeekday: 2)
        let calendar = schedule.workWeek(in: device)
        // Sunday is 23 hours long. The following Monday must remain outside the sheet.
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 2)))
        let sunday = try XCTUnwrap(calendar.date(byAdding: .day, value: 6, to: monday))
        let nextMonday = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: monday))
        let overnight = TimeEntry(from: monday - 3600, to: monday + 3600)
        overnight.breaks = [BreakEntry(start: monday - 900, end: monday + 900)]
        let entries = [
            overnight,
            TimeEntry(from: monday + 8 * 3600, to: monday + 12 * 3600),
            TimeEntry(from: monday + 13 * 3600, to: monday + 17 * 3600),
            TimeEntry(from: sunday - 1800, to: sunday + 900),
            TimeEntry(from: nextMonday, to: nextMonday + 3600)
        ]
        let now = nextMonday - 900
        let service = makeService()
        _ = try service.clockIn(at: now - 1800).get()
        let clock = service.loadSnapshot(now: now)
        let progress = WeeklyProgress(containing: now, entries: entries, targetMinutes: 2400,
                                      clock: clock, calendar: calendar)
        let sheet = schedule.range(containing: now, calendar: device)
        XCTAssertEqual(TimesheetWeek.ranges(in: sheet, calendar: calendar), [progress.week.start...(progress.week.end - 1)])
        let week = TimesheetWeek(range: sheet, entries: entries, clock: clock, now: now, calendar: calendar)
        XCTAssertEqual(week.days.map(\.id), (0..<7).map { calendar.date(byAdding: .day, value: $0, to: monday)! })
        XCTAssertEqual(week.days.map { $0.worked / 60 }, [525, 0, 0, 0, 0, 30, 45])
        XCTAssertEqual(week.sessions.flatMap(\.entries).count, 4)
        XCTAssertEqual(week.runningStart, now - 1800)
        XCTAssertEqual(week.days.last?.worked, progress.today)
        XCTAssertEqual(week.total, progress.worked)
        XCTAssertEqual(week.total / 3600, 10)
        XCTAssertFalse(week.hasRoundingDifference)
    }

    func testDecimalTotalUsesWorkedMinutesBeforeRoundingEachDay() throws {
        let calendar = Calendar(identifier: .iso8601)
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 9, day: 9)))
        let range = TimesheetSchedule().range(containing: monday, calendar: calendar)
        let entries = (0..<3).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: monday)!
            return TimeEntry(from: date, to: date + 5 * 60)
        }
        let week = TimesheetWeek(range: range, entries: entries, clock: nil, now: monday, calendar: calendar)
        XCTAssertEqual(week.days.map { $0.worked.timesheetHundredths }, [8, 8, 8, 0, 0, 0, 0])
        XCTAssertEqual(week.total, 15 * 60)
        XCTAssertEqual(week.total.timesheetHundredths, 25)
        XCTAssertTrue(week.hasRoundingDifference)
    }

    func testTimesheetWeeksRespectConfiguredStartAndPartialMonthBoundaries() throws {
        let schedule = TimesheetSchedule(frequency: .Monthly, firstWeekday: 4)
        let calendar = schedule.workWeek(in: Calendar(identifier: .gregorian))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 9, day: 11)))
        let sheet = schedule.range(containing: now, calendar: calendar)
        let ranges = TimesheetWeek.ranges(in: sheet, calendar: calendar)
        let weeks = ranges.map { TimesheetWeek(range: $0, entries: [], clock: nil, now: now, calendar: calendar) }
        XCTAssertEqual(weeks.map { $0.days.count }, [3, 7, 7, 7, 6])
        XCTAssertEqual(weeks.flatMap(\.days).map { calendar.component(.day, from: $0.id) }, Array(1...30))
        XCTAssertTrue(weeks.allSatisfy { $0.total == 0 })
    }

    func testWorkWeekUsesConfiguredWeekdayOnlyForWeekBasedSchedules() throws {
        var device = Calendar(identifier: .gregorian)
        device.firstWeekday = 1
        let friday = try XCTUnwrap(device.date(from: DateComponents(year: 2026, month: 12, day: 11)))
        for schedule in [PayPeriodSchedule.Weekly, .Biweekly, .EveryFourWeeks] {
            let calendar = schedule.workWeekCalendar(periodEnd: friday, calendar: device)
            XCTAssertEqual(calendar.firstWeekday, 7) // Saturday
        }
        for schedule in [PayPeriodSchedule.Monthly, .FirstAndSixteenth] {
            XCTAssertEqual(schedule.workWeekCalendar(periodEnd: friday, calendar: device).firstWeekday, 1)
        }
    }

    func testTimesheetSettingsReadOlderFormatsAndPersistNewChoices() throws {
        let calendar = Calendar.current
        let tuesday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 7, day: 23)))
        userDefaults.set(tuesday.rawValue, forKey: SharedData.Keys.endOfLastPayPeriod.rawValue)
        userDefaults.weeklyTargetMinutes = 37 * 60 + 30
        XCTAssertEqual(userDefaults.timesheetSchedule.firstWeekday, 4)

        userDefaults.set("Biweekly", forKey: SharedData.Keys.payPeriodSchedule.rawValue)
        var schedule = userDefaults.timesheetSchedule
        XCTAssertEqual(schedule.frequency, .Biweekly)
        XCTAssertEqual(schedule.firstWeekday, 4)
        XCTAssertEqual(schedule.cycleStart, calendar.date(byAdding: .day, value: 1, to: tuesday))
        userDefaults.set("Monthly", forKey: SharedData.Keys.payPeriodSchedule.rawValue)
        XCTAssertEqual(userDefaults.timesheetSchedule.monthlyEndDay, 23)

        schedule.frequency = .Monthly
        schedule.firstWeekday = 2
        schedule.monthlyEndDay = 15
        userDefaults.timesheetSchedule = schedule
        let reopened = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        XCTAssertEqual(reopened.timesheetSchedule, schedule)
        XCTAssertEqual(reopened.weeklyTargetMinutes, 37 * 60 + 30)
        XCTAssertEqual(reopened.endOfLastPayPeriod, tuesday)
    }

    func testLongerTimesheetsIncludeWholeWeeksBeforeAndAfterChosenStart() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        // The preceding cycle spans the daylight saving change.
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
        for (frequency, days) in [(PayPeriodSchedule.Biweekly, 14), (.EveryFourWeeks, 28)] {
            var schedule = TimesheetSchedule(frequency: frequency)
            schedule.setCycleStart(monday + 9 * 3600, calendar: calendar)
            let previous = try XCTUnwrap(calendar.date(byAdding: .day, value: -days, to: monday))
            let next = try XCTUnwrap(calendar.date(byAdding: .day, value: days, to: monday))
            XCTAssertEqual(schedule.range(containing: monday - 1, calendar: calendar), previous...(monday - 1))
            XCTAssertEqual(schedule.range(containing: monday, calendar: calendar), monday...(next - 1))
            XCTAssertEqual(schedule.range(containing: next - 1, calendar: calendar), monday...(next - 1))
            XCTAssertEqual(schedule.range(containing: next, calendar: calendar).lowerBound, next)
            let entries = [TimeEntry(from: next - 3600, to: next), TimeEntry(from: monday, to: monday + 3600),
                           TimeEntry(from: monday - 3600, to: monday)]
            let history = entries.group(by: schedule, calendar: calendar)
            XCTAssertEqual(history.map(\.timeEntries.count), [2, 1])
            XCTAssertEqual(history.first?.range, schedule.range(containing: next - 3600, calendar: calendar))
            let week = WeeklyProgress(containing: next - 1, entries: entries, targetMinutes: 2400,
                                      calendar: schedule.workWeek(in: calendar))
            XCTAssertEqual(week.worked, 3600)
        }
    }

    func testMonthlyAndTwiceMonthlyRangesIncludeTheEntireLastDay() throws {
        let calendar = Calendar(identifier: .gregorian)
        func date(_ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: 2024, month: month, day: day))!
        }
        var schedule = TimesheetSchedule(frequency: .Monthly)
        let februaryEnd = date(3, 1) - 1
        XCTAssertEqual(schedule.range(containing: februaryEnd, calendar: calendar), date(2, 1)...februaryEnd)
        schedule.monthlyEndDay = 30
        XCTAssertEqual(schedule.range(containing: februaryEnd, calendar: calendar), date(1, 31)...februaryEnd)
        XCTAssertEqual(schedule.range(containing: date(3, 1), calendar: calendar), date(3, 1)...(date(3, 31) - 1))
        schedule.frequency = .FirstAndSixteenth
        let firstEnd = date(2, 16) - 1
        XCTAssertEqual(schedule.range(containing: firstEnd, calendar: calendar), date(2, 1)...firstEnd)
        XCTAssertEqual(schedule.range(containing: date(2, 16), calendar: calendar), date(2, 16)...februaryEnd)
    }

    func testRunningLegacySessionSplitsAtBothWeekAndDayBoundaries() throws {
        let monday = makeDate(hour: 0, minute: 0)
        let service = makeService()
        _ = try service.clockIn(at: monday - 3600).get()
        userDefaults.breaks = [BreakEntry(start: monday - 900, end: monday + 900)]
        var device = Calendar.current
        device.firstWeekday = 1
        let calendar = PayPeriodSchedule.Weekly.workWeekCalendar(periodEnd: monday - 3600, calendar: device)
        func progress(at date: Date) -> WeeklyProgress {
            WeeklyProgress(containing: date, entries: [], targetMinutes: 40 * 60,
                           clock: service.loadSnapshot(now: date), calendar: calendar)
        }

        let firstHour = progress(at: monday + 3600)
        XCTAssertEqual(firstHour.today, 45 * 60)
        XCTAssertEqual(firstHour.worked, 45 * 60)
        let tuesday = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: monday))
        let nextDay = progress(at: tuesday + 1800)
        XCTAssertEqual(nextDay.today, 1800)
        XCTAssertEqual(nextDay.worked, tuesday.timeIntervalSince(monday) - 900 + 1800)
    }

    func testFiveEightHourDaysMeetDefaultWeeklyTarget() throws {
        let calendar = Calendar(identifier: .iso8601)
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 8)))
        let entries = try (0..<5).map { day in
            let start = try XCTUnwrap(calendar.date(byAdding: .day, value: day, to: monday))
            return TimeEntry(from: start, to: start + 8 * 3600)
        }
        let progress = WeeklyProgress(containing: monday, entries: entries,
                                      targetMinutes: userDefaults.weeklyTargetMinutes, calendar: calendar)
        XCTAssertEqual(progress.target, 40 * 3600)
        XCTAssertEqual(progress.today, 8 * 3600)
        XCTAssertEqual(progress.worked, progress.target)
        XCTAssertEqual(progress.remaining, 0)
        XCTAssertEqual(progress.overTarget, 0)
    }

    func testCustomWeeklyTargetSurvivesPayPeriodChangeAndCountsExcess() throws {
        userDefaults.weeklyTargetMinutes = 7 * 60 + 30
        userDefaults.set(PayPeriodSchedule.Monthly.rawValue, forKey: SharedData.Keys.payPeriodSchedule.rawValue)
        userDefaults.endOfLastPayPeriod = makeDate(hour: 0, minute: 0)

        let reopened = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let entry = TimeEntry(from: makeDate(hour: 8, minute: 0), to: makeDate(hour: 17, minute: 0))
        entry.breaks = [BreakEntry(start: makeDate(hour: 12, minute: 0), end: makeDate(hour: 13, minute: 0))]
        let progress = WeeklyProgress(containing: entry.end, entries: [entry], targetMinutes: reopened.weeklyTargetMinutes)
        XCTAssertEqual(progress.worked, 8 * 3600)
        XCTAssertEqual(progress.remaining, 0)
        XCTAssertEqual(progress.overTarget, 30 * 60)
    }

    func testWeeklyBoundarySplitsWorkAndLegacyDeductionsAtLocalMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        calendar.firstWeekday = 2 // Monday
        // The preceding week is one hour shorter because daylight saving time began on Sunday.
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
        let overnight = TimeEntry(from: midnight - 3600, to: midnight + 3600)
        overnight.breaks = [BreakEntry(start: midnight - 900, end: midnight + 900)]
        let entries = [
            TimeEntry(from: midnight - 3 * 3600, to: midnight - 3600),
            overnight,
            TimeEntry(from: midnight + 3600, to: midnight + 2 * 3600)
        ]
        let previous = WeeklyProgress(containing: midnight - 1, entries: entries, targetMinutes: 120, calendar: calendar)
        let current = WeeklyProgress(containing: midnight, entries: entries, targetMinutes: 120, calendar: calendar)
        XCTAssertEqual(previous.week.end, midnight)
        XCTAssertEqual(current.week.start, midnight)
        XCTAssertEqual(previous.today, 2 * 3600 + 45 * 60)
        XCTAssertEqual(current.today, 3600 + 45 * 60)
        XCTAssertEqual(previous.overTarget, 45 * 60)
        XCTAssertEqual(current.remaining, 15 * 60)
        XCTAssertEqual(current.overTarget, 0)
        XCTAssertEqual(previous.worked + current.worked, entries.totalOnTheClock)

        let history = [overnight].group(by: TimesheetSchedule(firstWeekday: 2), calendar: calendar)
        XCTAssertEqual(history.map(\.range.lowerBound), [midnight, previous.week.start])
        XCTAssertEqual(history.map(\.worked), [2700, 2700])
        XCTAssertEqual(history.reduce(0) { $0 + $1.worked }, overnight.onTheClock)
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
        let url = makeStoreURL()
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
        let url = makeStoreURL()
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

    // Deliver on a background queue just as WCSession does, without requiring
    // a paired device for the test plan.
    @MainActor
    private func sendWatchRequest(_ request: WatchClockRequest, to phone: PhoneWatchConnectivityManager,
                                  queue: WatchClockQueue? = nil) async throws -> WatchClockReply {
        let result: WatchClockReply? = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                phone.session(.default, didReceiveMessage: queue?.message ?? request.message) { reply in
                    continuation.resume(returning: WatchClockReply(reply, for: request))
                }
            }
        }
        return try XCTUnwrap(result)
    }

    private struct ExportedEntry: Decodable {
        let start: Date
        let end: Date
        let notes: String
        let breaks: [BreakEntry]
    }

    private func makeStoreURL() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        addTeardownBlock {
            // SwiftData can still have SQLite files open when XCTest starts teardown.
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: NSManagedObjectModel())
            try coordinator.destroyPersistentStore(at: url, type: .sqlite)
        }
        return url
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
