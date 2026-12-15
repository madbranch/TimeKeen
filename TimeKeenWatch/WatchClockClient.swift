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
    private var inFlight: (action: WatchClockRequest, previous: WatchClockUpdate.Status)?
    private var lastTap: ContinuousClock.Instant?
    var confirmation: WatchClockUpdate?
    var errorMessage: String?
    var pendingActions: [WatchClockRequest] { isProcessing ? [] : mirror.queue.actions }
    var syncError: String? { mirror.syncError }
    var conflicts: [WatchClockRequest] { mirror.conflicts }
    private var reachable: Bool {
        WCSession.default.activationState == .activated && WCSession.default.isReachable
    }

    // A push can beat the reply. Keep the tapped action on screen until
    // the phone responds, while still updating the complication immediately.
    var isProcessing: Bool { inFlight != nil }
    var status: WatchClockUpdate.Status? {
        if let known = inFlight?.previous ?? mirror.status { return known }
        // A first launch away from the phone can still start a session.
        return isRefreshing ? nil : .clockedOut(end: nil)
    }

    func progress(at now: Date) -> (today: TimeInterval, worked: TimeInterval, target: TimeInterval)? {
        mirror.progress(at: now)
    }

    private func apply(_ update: WatchClockUpdate) {
        let previousOffset = mirror.queue.offset
        let previousID = mirror.queue.id
        let changed = mirror.apply(update)
        let queueChanged = previousID != mirror.queue.id || previousOffset != mirror.queue.offset
        if changed || queueChanged {
            WidgetCenter.shared.reloadTimelines(ofKind: WatchClockMirror.complicationKind)
        }
        if queueChanged && !isProcessing { scheduleBackgroundSync() }
        if let confirmation, confirmation.status != status {
            self.confirmation = nil
        }
    }

    func activate() {
#if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("snapshot-workday") {
            // watchOS displays the simulator's actual time. Anchor the sample
            // session to it and share the same state with the complication.
            let now = Date.now
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: now)
            let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
            let firstDay = calendar.date(byAdding: .day, value: -2, to: today)!
            let progress = WatchClockUpdate.Progress(
                savedByDay: [firstDay: 7.5 * 3600, yesterday: 9.5 * 3600, today: 3600],
                firstWeekday: calendar.component(.weekday, from: firstDay),
                target: 40 * 3600, minuteInterval: 15, legacyBreaks: []
            )
            // Align the second-by-second timer with the minute-based totals.
            let minute = calendar.dateInterval(of: .minute, for: now)!.start
            apply(WatchClockUpdate(status: .working(start: minute - 26 * 60, deducted: 0),
                                   capturedAt: now, progress: progress))
            isRefreshing = false
            return
        }
#endif
        guard !isProcessing, !isActivating else { return }
        isRefreshing = true
        // Activation or the first status reply can stall away from the phone.
        if mirror.status == nil {
            Task {
                try? await Task.sleep(for: .seconds(1))
                isRefreshing = false
            }
        }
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

    func enterBackground() {
        confirmation = nil
        if let inFlight { finishWaiting(for: inFlight.action) }
    }

    private func refresh() {
        let session = WCSession.default
        if let cached = WatchClockUpdate.decode(session.receivedApplicationContext) {
            apply(cached)
        }
        if !pendingActions.isEmpty { scheduleBackgroundSync() }
        guard WKApplication.shared().applicationState == .active || !pendingActions.isEmpty,
              session.isReachable, !isProcessing else {
            isRefreshing = false
            return
        }
        transmit(.status)
    }

    // Context delivery continues even if watchOS suspends or terminates the app.
    private func scheduleBackgroundSync() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let message = pendingActions.isEmpty ? [:] : mirror.queue.message
        do {
            try session.updateApplicationContext(message)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func discardConflicts() {
        mirror.discardConflicts()
    }

    func timeChoice(now: Date) -> ClockTimeChoice? {
        guard !isProcessing, let status, status.isWorking != nil else { return nil }
        var start: Date?
        if case .working(let date, _) = status { start = date }
        return ClockTimeChoice(now: now, start: start, revision: mirror.revision,
                               minuteInterval: mirror.minuteInterval)
    }

    func confirm(_ choice: ClockTimeChoice, at date: Date, now: Date) {
        guard let current = timeChoice(now: now), current.revision == choice.revision,
              current.start == choice.start else {
            errorMessage = TimeClockActionError.sessionChanged.localizedDescription
            return
        }
        send(choice.start == nil ? .clockIn(date, confirmedAt: now) : .clockOut(date, confirmedAt: now))
    }

    private func send(_ request: WatchClockRequest) {
        guard !isProcessing, let previous = status else { return }
        if let lastTap, ContinuousClock.now - lastTap < .milliseconds(600) { return }
        guard mirror.enqueue(request) else {
            errorMessage = TimeClockActionError.unavailable.localizedDescription
            return
        }
        lastTap = .now
        confirmation = nil
        isRefreshing = false
        if reachable && mirror.queue.actions.count == 1 {
            inFlight = (request, previous)
            transmit(request)
            // Reachability can lag behind a disconnect. Don't block the next
            // tap for the duration of WatchConnectivity's reply timeout.
            Task {
                try? await Task.sleep(for: .seconds(1))
                finishWaiting(for: request)
            }
        } else {
            WidgetCenter.shared.reloadTimelines(ofKind: WatchClockMirror.complicationKind)
            scheduleBackgroundSync()
            if reachable { transmit(.status) }
        }
    }

    private func finishWaiting(for request: WatchClockRequest) {
        guard inFlight?.action == request else { return }
        inFlight = nil
        if !pendingActions.isEmpty {
            WidgetCenter.shared.reloadTimelines(ofKind: WatchClockMirror.complicationKind)
            scheduleBackgroundSync()
        }
    }

    private func transmit(_ request: WatchClockRequest) {
        let queue = mirror.queue
        let message = queue.actions.isEmpty ? request.message : queue.message
        WCSession.default.sendMessage(message) { @Sendable [weak self] reply in
            let reply = WatchClockReply(reply, for: request)
            Task { @MainActor in
                guard let self else { return }
                self.isRefreshing = false
                guard let reply else {
                    self.finishWaiting(for: request)
                    self.errorMessage = TimeClockActionError.unavailable.localizedDescription
                    return
                }
                self.apply(reply.update)
                guard self.inFlight?.action == request else { return }
                self.inFlight = nil
                switch reply.outcome {
                case .confirmed where reply.update.receipt?.id == queue.id &&
                    reply.update.receipt?.count == queue.offset + queue.actions.count &&
                    self.pendingActions.isEmpty && self.status == reply.update.status:
                    self.errorMessage = nil
                    self.confirmation = reply.update
                case .failed(let message):
                    // Keep the original tap for review or a storage retry.
                    self.scheduleBackgroundSync()
                    WidgetCenter.shared.reloadTimelines(ofKind: WatchClockMirror.complicationKind)
                    self.errorMessage = message ?? TimeClockActionError.unavailable.localizedDescription
                default:
                    break
                }
            }
        } errorHandler: { @Sendable [weak self] _ in
            Task { @MainActor in
                self?.isRefreshing = false
                self?.finishWaiting(for: request)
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
        Task { @MainActor in refresh() }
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
