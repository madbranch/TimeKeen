import Foundation
import Observation
import WatchKit
import WidgetKit
@preconcurrency import WatchConnectivity

@MainActor
@Observable
final class WatchClockClient: NSObject, WCSessionDelegate {
    private var mirror = WatchClockMirror(userDefaults: SharedData.userDefaults)
    private var isActivating = false
    private(set) var isRefreshing = true
    private var pendingStatus: WatchClockUpdate.Status?
    var confirmation: WatchClockUpdate?
    var errorMessage: String?

    // A push can beat the reply. Keep the tapped action on screen until
    // the phone responds, while still updating the complication immediately.
    var isProcessing: Bool { pendingStatus != nil }
    var status: WatchClockUpdate.Status? { pendingStatus ?? mirror.status }

    private func apply(_ update: WatchClockUpdate) {
        if mirror.apply(update) {
            WidgetCenter.shared.reloadTimelines(ofKind: WatchClockMirror.complicationKind)
        }
        if let confirmation, confirmation.status != status {
            self.confirmation = nil
        }
    }

    func activate() {
        guard !isProcessing, !isActivating else { return }
        isRefreshing = true
        let session = WCSession.default
        session.delegate = self
        if session.activationState == .activated {
            refresh()
        } else {
            isActivating = true
            session.activate()
        }
    }

    func receiveBackgroundUpdates() async {
        // Keep the background task alive until WatchConnectivity drains the
        // queued updates, including when the app launched without a window.
        activate()
        while isActivating || WCSession.default.hasContentPending {
            do {
                try await Task.sleep(for: .milliseconds(100))
            } catch {
                return
            }
        }
    }

    private func refresh() {
        let session = WCSession.default
        if let cached = WatchClockUpdate.decode(session.receivedApplicationContext) {
            apply(cached)
        }
        guard WKApplication.shared().applicationState == .active,
              session.isReachable, !isProcessing else {
            isRefreshing = false
            return
        }
        send(.status)
    }

    func send(_ request: WatchClockRequest) {
        let isAction = request != .status
        guard !isProcessing else { return }
        if isAction { confirmation = nil }
        guard WCSession.default.isReachable else {
            isRefreshing = false
            if isAction { errorMessage = String(localized: "Connect to your iPhone to check the clock.") }
            return
        }
        if isAction { pendingStatus = mirror.status }
        isRefreshing = !isAction
        WCSession.default.sendMessage(request.message) { @Sendable [weak self] reply in
            let reply = WatchClockReply(reply, for: request)
            Task { @MainActor in
                guard let self else { return }
                if isAction { self.pendingStatus = nil }
                self.isRefreshing = false
                guard let reply else {
                    self.errorMessage = TimeClockActionError.unavailable.localizedDescription
                    return
                }
                self.apply(reply.update)
                switch reply.outcome {
                case .refreshed:
                    break
                case .confirmed:
                    self.errorMessage = nil
                    if self.status == reply.update.status {
                        self.confirmation = reply.update
                    }
                case .failed(let message):
                    self.errorMessage = message ?? TimeClockActionError.unavailable.localizedDescription
                }
            }
        } errorHandler: { @Sendable [weak self] error in
            Task { @MainActor in
                if isAction {
                    self?.pendingStatus = nil
                    self?.errorMessage = error.localizedDescription
                } else {
                    self?.isRefreshing = false
                }
            }
        }
    }

    private nonisolated func receive(_ message: [String: Any]) {
        guard let update = WatchClockUpdate.decode(message) else { return }
        Task { @MainActor in apply(update) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        receive(userInfo)
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { Task { @MainActor in refresh() } }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            isActivating = false
            if let error {
                isRefreshing = false
                errorMessage = error.localizedDescription
            } else {
                refresh()
            }
        }
    }
}
