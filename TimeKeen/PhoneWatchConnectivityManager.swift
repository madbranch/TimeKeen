import Foundation
import OSLog
import SwiftData
@preconcurrency import WatchConnectivity

@MainActor
final class PhoneWatchConnectivityManager: NSObject, WCSessionDelegate {
    private let clock: TimeClockManager
    private let context: ModelContext

    init(clock: TimeClockManager, context: ModelContext) {
        self.clock = clock
        self.context = context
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
        return WatchClockUpdate(status: status, capturedAt: .now)
    }

    private func publish() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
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

    func handle(_ request: WatchClockRequest) -> (WatchClockUpdate, String?) {
        let result: Result<TimeClockMutationResult, TimeClockActionError>
        switch request {
        case .status:
            clock.refresh(at: .now)
            return (update(), nil)
        case .clockIn(let date):
            result = clock.perform(.clockIn, at: date)
        case .clockOut(let date):
            result = clock.perform(.clockOut, at: date)
        }
        if case .failure(let error) = result {
            return (update(), error.localizedDescription)
        }
        return (update(), nil)
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard let request = WatchClockRequest(message: message) else {
            replyHandler(["success": false, "message": "Invalid request."])
            return
        }
        // WCSession delivers requests on its serial background queue.
        let (update, error) = DispatchQueue.main.sync { handle(request) }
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
