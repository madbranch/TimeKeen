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
    private(set) var isProcessing = false
    var errorMessage: String?

    var status: WatchClockUpdate.Status? { mirror.status }

    private func apply(_ update: WatchClockUpdate) {
        if mirror.apply(update) {
            WidgetCenter.shared.reloadTimelines(ofKind: WatchClockMirror.complicationKind)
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
        guard WCSession.default.isReachable else {
            isRefreshing = false
            if isAction { errorMessage = String(localized: "Connect to your iPhone to check the clock.") }
            return
        }
        isProcessing = isAction
        isRefreshing = !isAction
        WCSession.default.sendMessage(request.message) { @Sendable [weak self] reply in
            let update = WatchClockUpdate.decode(reply)
            let success = reply["success"] as? Bool
            let message = reply["message"] as? String
            Task { @MainActor in
                guard let self else { return }
                if isAction { self.isProcessing = false }
                self.isRefreshing = false
                guard let update, let success else {
                    self.errorMessage = TimeClockActionError.unavailable.localizedDescription
                    return
                }
                self.apply(update)
                if isAction { self.errorMessage = success ? nil : message }
            }
        } errorHandler: { @Sendable [weak self] error in
            Task { @MainActor in
                if isAction {
                    self?.isProcessing = false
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
