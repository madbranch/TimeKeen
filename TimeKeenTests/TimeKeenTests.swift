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
        let firstTap = ContinuousClock.now

        manager.handle(.clockIn, at: now, tap: firstTap)
        userDefaults.notes = "Review"
        manager.handle(.clockIn, at: now, tap: firstTap + .milliseconds(50))
        manager.handle(.clockOut, at: now, tap: firstTap + .milliseconds(150))
        XCTAssertTrue(manager.snapshot.canClockOut)
        XCTAssertTrue(entries.isEmpty)

        let stopTap = firstTap + .seconds(2)
        manager.handle(.clockOut, at: now, tap: stopTap)
        manager.handle(.clockOut, at: now, tap: stopTap + .milliseconds(50))
        manager.handle(.clockIn, at: now, tap: stopTap + .milliseconds(150))
        XCTAssertTrue(manager.snapshot.canClockIn)
        XCTAssertNil(manager.error)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.notes, "Review")
        XCTAssertEqual(entries.first?.onTheClock, 15 * 60)
    }

    @MainActor
    func testBothWatchTapsUpdateComplicationAndSaveOneSessionAcrossPhoneRelaunch() async throws {
        let url = try makeStoreURL()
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
        func phone(_ service: TimeClockActionService) -> PhoneWatchConnectivityManager {
            PhoneWatchConnectivityManager(clock: TimeClockManager(service: service), context: context, userDefaults: userDefaults)
        }
        let start = makeDate(hour: 9, minute: 2)
        let end = makeDate(hour: 10, minute: 9)
        var watch = WatchClockMirror(userDefaults: userDefaults)
        XCTAssertTrue(watch.enqueue(.clockIn(start)))
        XCTAssertTrue(watch.enqueue(.clockOut(end)))
        let failure = try await sendWatchRequest(.status, to: phone(makeService()), queue: watch.queue)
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
        clock.handle(.clockOut, at: makeDate(hour: 12, minute: 2))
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
        clock.handle(.clockIn, at: tap)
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
        clock.handle(.clockIn, at: start)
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
        let url = try makeStoreURL()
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
        XCTAssertEqual(previous.overTarget, 45 * 60)
        XCTAssertEqual(current.remaining, 15 * 60)
        XCTAssertEqual(current.overTarget, 0)
        XCTAssertEqual(previous.worked + current.worked, entries.totalOnTheClock)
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
