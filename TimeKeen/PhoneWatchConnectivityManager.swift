import Foundation
import OSLog
import SwiftData
@preconcurrency import WatchConnectivity

@MainActor
final class PhoneWatchConnectivityManager: NSObject, WCSessionDelegate {
    private let clock: TimeClockManager
    private let context: ModelContext
    private let userDefaults: UserDefaults
    private var receipt: WatchClockReceipt?
    private var isReplaying = false

    init(clock: TimeClockManager, context: ModelContext, userDefaults: UserDefaults = .standard) {
        self.clock = clock
        self.context = context
        self.userDefaults = userDefaults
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

    func update() -> WatchClockUpdate {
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
        return WatchClockUpdate(status: status, capturedAt: .now, receipt: receipt)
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

    private func perform(_ request: WatchClockRequest) -> String? {
        let result: Result<TimeClockMutationResult, TimeClockActionError>
        switch request {
        case .status:
            clock.refresh(at: .now)
            return nil
        case .clockIn(let date):
            result = clock.perform(.clockIn, at: date)
        case .clockOut(let date):
            result = clock.perform(.clockOut, at: date)
        }
        if case .failure(let error) = result {
            return error.localizedDescription
        }
        return nil
    }

    // Live delivery on reconnect can race the background context. Record each
    // successful tap, including a start whose matching stop couldn't be saved.
    private func replay(_ queue: WatchClockQueue) {
        let key = "WatchClockCount.\(queue.id)"
        var count = userDefaults.integer(forKey: key)
        var failure: String?
        isReplaying = true
        if count < queue.offset {
            failure = TimeClockActionError.unavailable.localizedDescription
        } else {
            for action in queue.actions.dropFirst(count - queue.offset) {
                failure = perform(action)
                if failure != nil { break }
                count += 1
                userDefaults.set(count, forKey: key)
            }
        }
        isReplaying = false
        receipt = WatchClockReceipt(id: queue.id, count: count, error: failure)
        userDefaults.set(try? JSONEncoder().encode(receipt), forKey: "WatchClockReceipt")
        clock.refresh(at: .now)
        publish()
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
            let error = request.flatMap(perform)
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
