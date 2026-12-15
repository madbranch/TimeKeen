import Foundation
import OSLog
import SwiftData
@preconcurrency import WatchConnectivity

@MainActor
final class PhoneWatchConnectivityManager: NSObject, WCSessionDelegate {
    private let clock: TimeClockManager
    private let context: ModelContext
    private let userDefaults: UserDefaults
    private let settings: UserDefaults
    private let dateProvider: DateProvider
    private var receipt: WatchClockReceipt?
    private var isReplaying = false

    init(clock: TimeClockManager, context: ModelContext, userDefaults: UserDefaults = .standard,
         settings: UserDefaults = SharedData.userDefaults ?? .standard, dateProvider: DateProvider = RealDateProvider()) {
        self.clock = clock
        self.context = context
        self.userDefaults = userDefaults
        self.settings = settings
        self.dateProvider = dateProvider
        if let data = userDefaults.data(forKey: "WatchClockReceipt") {
            receipt = try? JSONDecoder().decode(WatchClockReceipt.self, from: data)
        }
        super.init()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        clock.didChange = { [weak self] in self?.publish() }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func update(at now: Date? = nil) -> WatchClockUpdate {
        let snapshot = clock.snapshot
        let status: WatchClockUpdate.Status
        if snapshot.canClockOut, let start = snapshot.clockInDate {
            status = .working(start: start, deducted: snapshot.sinceClockIn - snapshot.clockInDuration)
        } else if snapshot.canClockIn {
            var end: Date?
            if let id = snapshot.lastClockOutID {
                let entry = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.persistentModelID == id })
                end = try? context.fetch(entry).first?.end
            }
            status = .clockedOut(end: end)
        } else {
            status = .unavailable
        }
        // The mirror orders replies by capture time even when the work clock is frozen.
        return WatchClockUpdate(status: status, capturedAt: .now, receipt: receipt, revision: snapshot.revision,
                                progress: progress(at: now ?? dateProvider.now, snapshot: snapshot))
    }

    private func progress(at now: Date, snapshot: TimeClockSnapshot) -> WatchClockUpdate.Progress? {
        let calendar = settings.timesheetSchedule.workWeek(in: .current)
        let week = calendar.dateInterval(of: .weekOfYear, for: now)!
        // A short session rounded up at midnight can already count toward next week.
        let end = calendar.date(byAdding: .day, value: 1, to: week.end)!
        let interval = DateInterval(start: week.start, end: end)
        do {
            let entries = try context.fetch(FetchDescriptor<TimeEntry>(predicate: TimeEntry.overlapping(interval)))
            let summary = TimesheetWeek(range: week.start...(end - 1), entries: entries, clock: nil,
                                        now: now, calendar: calendar)
            return WatchClockUpdate.Progress(
                savedByDay: Dictionary(uniqueKeysWithValues: summary.days.map { ($0.id, $0.worked) }),
                firstWeekday: calendar.firstWeekday, target: TimeInterval(settings.weeklyTargetMinutes) * 60,
                minuteInterval: settings.minuteInterval, legacyBreaks: snapshot.legacyBreaks
            )
        } catch {
            Logger().error("Could not load hours for the Watch: \(error)")
            return nil
        }
    }

    private func publish() {
        guard !isReplaying else { return }
        let session = WCSession.default
        guard session.delegate === self, session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled else { return }
        let current = update()
        let message = current.message
        let previous = WatchClockUpdate.decode(session.applicationContext)
        do {
            try session.updateApplicationContext(message)
        } catch {
            Logger().error("Could not update the Watch clock context: \(error)")
        }
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { @Sendable error in
                Logger().debug("Watch clock will refresh from context: \(error)")
            }
        } else if session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0,
                  previous?.status.isWorking != current.status.isWorking {
            // Reserve priority transfers for changes visible on the watch face.
            session.transferCurrentComplicationUserInfo(message)
        }
    }

    private func perform(_ request: WatchClockRequest) -> TimeClockActionError? {
        let result: Result<TimeClockMutationResult, TimeClockActionError>
        switch request {
        case .status:
            clock.refresh(at: dateProvider.now)
            return nil
        case .clockIn(let date, let tap):
            result = clock.perform(.clockIn, at: date, confirmedAt: tap)
        case .clockOut(let date, let tap):
            result = clock.perform(.clockOut, at: date, confirmedAt: tap)
        }
        if case .failure(let error) = result {
            return error
        }
        return nil
    }

    // Older paired builds sent single taps without a queue or revision.
    // Compare them with the original transition, even after a backdated edit.
    private func performLegacyRequest(_ request: WatchClockRequest) -> TimeClockActionError? {
        if let lastTap = clock.snapshot.lastTap {
            switch request {
            case .clockIn(let date, let tap) where clock.snapshot.canClockIn && (tap ?? date) <= lastTap,
                 .clockOut(let date, let tap) where clock.snapshot.canClockOut && (tap ?? date) < lastTap:
                return .sessionChanged
            default:
                break
            }
        }
        return perform(request)
    }

    // Live delivery on reconnect can race the background context. Record each
    // successful tap, including a start whose matching stop couldn't be saved.
    private func replay(_ queue: WatchClockQueue) {
        isReplaying = true
        clock.refresh(at: dateProvider.now)
        receipt = process(queue)
        isReplaying = false
        userDefaults.set(try? JSONEncoder().encode(receipt), forKey: "WatchClockReceipt")
        clock.refresh(at: dateProvider.now)
        publish()
    }

    private func process(_ queue: WatchClockQueue) -> WatchClockReceipt {
        let key = "WatchClockReceipt.\(queue.id)"
        var progress = userDefaults.data(forKey: key).flatMap {
            try? JSONDecoder().decode(WatchClockReceipt.self, from: $0)
        } ?? WatchClockReceipt(id: queue.id, count: userDefaults.integer(forKey: "WatchClockCount.\(queue.id)"))

        // An old background delivery must neither clear a conflict nor apply
        // the discarded taps after the user has reviewed them on the Watch.
        guard progress.isConflict != true, progress.count < queue.offset + queue.actions.count else {
            return progress
        }
        func conflict() -> WatchClockReceipt {
            progress.isConflict = true
            progress.error = WatchClockReceipt.conflictMessage
            userDefaults.set(try? JSONEncoder().encode(progress), forKey: key)
            return progress
        }

        // When a reply was lost, resume from the clock revision produced by
        // the accepted prefix, even if the Watch still sends the entire queue.
        let expected = progress.count == queue.offset ? queue.baseRevision : progress.revision
        guard progress.count >= queue.offset else { return conflict() }
        if expected != clock.snapshot.revision {
            // A first launch offline can start work without a phone update.
            // Never infer the target of a stop from its timestamp alone.
            guard expected == nil, progress.count == queue.offset, clock.snapshot.canClockIn,
                  case .clockIn(let date, let tap) = queue.actions.first,
                  let lastTap = clock.snapshot.lastTap, (tap ?? date) > lastTap else { return conflict() }
        }
        for action in queue.actions.dropFirst(progress.count - queue.offset) {
            if let error = perform(action) {
                switch error {
                case .persistenceUnavailable, .unavailable:
                    progress.error = error.localizedDescription
                    return progress
                default:
                    return conflict()
                }
            }
            progress = WatchClockReceipt(id: queue.id, count: progress.count + 1, revision: clock.snapshot.revision)
            userDefaults.set(try? JSONEncoder().encode(progress), forKey: key)
        }
        return progress
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let queue = WatchClockQueue.decode(applicationContext), !queue.actions.isEmpty else { return }
        DispatchQueue.main.sync { replay(queue) }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let queue = WatchClockQueue.decode(message)
        let request = WatchClockRequest(message: message)
        guard queue != nil || request != nil else {
            replyHandler(["success": false, "message": "Invalid request."])
            return
        }
        // WCSession delivers requests on its serial background queue.
        let (update, error) = DispatchQueue.main.sync {
            if let queue {
                replay(queue)
                return (self.update(), receipt?.error)
            }
            let error = request.flatMap(performLegacyRequest)?.localizedDescription
            return (self.update(), error)
        }
        var reply = update.message
        reply["success"] = error == nil
        reply["message"] = error ?? ""
        replyHandler(reply)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor in publish() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in publish() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
