import Foundation

// Keep the original Watch clock-out message compatible during paired upgrades.
enum WatchClockRequest: Codable, Equatable, Sendable {
    case status
    // Older queues contain only the raw tap. New queues keep the user's
    // selection even if rounding settings change before the phone reconnects.
    case clockIn(Date, confirmedAt: Date? = nil)
    case clockOut(Date, confirmedAt: Date? = nil)

    var message: [String: Any] {
        switch self {
        case .status: return ["action": "status"]
        case .clockIn(let date, let tap), .clockOut(let date, let tap):
            var message: [String: Any] = ["timestamp": date.timeIntervalSince1970]
            if case .clockIn = self { message["action"] = "clockIn" } else { message["action"] = "clockOut" }
            if let tap { message["confirmedAt"] = tap.timeIntervalSince1970 }
            return message
        }
    }

    init?(message: [String: Any]) {
        guard let action = message["action"] as? String else { return nil }
        if action == "status" {
            self = .status
            return
        }
        guard let timestamp = message["timestamp"] as? TimeInterval, timestamp.isFinite else { return nil }
        let date = Date(timeIntervalSince1970: timestamp)
        var tap: Date?
        if let value = message["confirmedAt"] {
            guard let seconds = value as? TimeInterval, seconds.isFinite else { return nil }
            tap = Date(timeIntervalSince1970: seconds)
        }
        switch action {
        case "clockIn": self = .clockIn(date, confirmedAt: tap)
        case "clockOut": self = .clockOut(date, confirmedAt: tap)
        default: return nil
        }
    }
}

// Each background context replaces the previous one. Include every unacknowledged
// tap so the phone can receive just the latest context and still replay in order.
struct WatchClockQueue: Codable, Sendable {
    private(set) var id = UUID()
    private(set) var offset = 0
    private(set) var actions: [WatchClockRequest] = []
    private(set) var baseRevision: UUID?

    var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["queue": data]
    }

    static func decode(_ message: [String: Any]) -> Self? {
        guard let data = message["queue"] as? Data,
              let queue = try? JSONDecoder().decode(Self.self, from: data),
              queue.offset >= 0, queue.offset <= Int.max - queue.actions.count,
              !queue.actions.contains(.status) else { return nil }
        return queue
    }

    mutating func append(_ action: WatchClockRequest, revision: UUID?) {
        if actions.isEmpty { baseRevision = revision }
        actions.append(action)
    }

    mutating func acknowledge(_ receipt: WatchClockReceipt) {
        guard receipt.id == id, receipt.count > offset, receipt.count <= offset + actions.count else { return }
        actions.removeFirst(receipt.count - offset)
        offset = receipt.count
        // An update can already describe a different session by the time
        // it carries the receipt for the first part of this queue.
        baseRevision = receipt.revision
    }
}

struct WatchClockReceipt: Codable, Equatable, Sendable {
    static var conflictMessage: String {
        String(localized: "The iPhone clock changed. Check your timesheet before discarding these Watch taps.")
    }

    let id: UUID
    let count: Int
    var error: String?
    var revision: UUID?
    var isConflict: Bool?
}

struct WatchClockUpdate: Codable, Equatable, Sendable {
    // Only saved work travels in the totals. The Watch advances the running
    // session locally and can roll over midnight without another phone update.
    struct Progress: Codable, Equatable, Sendable {
        let savedByDay: [Date: TimeInterval]
        let firstWeekday: Int
        let target: TimeInterval
        let minuteInterval: Int
        let legacyBreaks: [DateInterval]
    }

    enum Status: Codable, Equatable, Sendable {
        case unavailable
        case clockedOut(end: Date?)
        case working(start: Date, deducted: TimeInterval)

        var isWorking: Bool? {
            switch self {
            case .unavailable: nil
            case .clockedOut: false
            case .working: true
            }
        }
    }

    let status: Status
    // Order replies, live messages and background context by the phone's
    // capture time. A rounded or corrected work timestamp can go backwards.
    let capturedAt: Date
    var receipt: WatchClockReceipt?
    var revision: UUID?
    var progress: Progress?

    var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["clock": data]
    }

    static func decode(_ message: [String: Any]) -> Self? {
        guard let data = message["clock"] as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

// Only a direct reply can confirm a tap. The same clock state may arrive
// first as a push, or come back with a rejected duplicate action.
struct WatchClockReply: Sendable {
    enum Outcome: Equatable, Sendable {
        case refreshed
        case confirmed
        case failed(String?)
    }

    let update: WatchClockUpdate
    let outcome: Outcome

    init?(_ reply: [String: Any], for request: WatchClockRequest) {
        guard let update = WatchClockUpdate.decode(reply),
              let success = reply["success"] as? Bool else { return nil }
        self.update = update
        let message = reply["message"] as? String
        guard success else {
            outcome = .failed(message)
            return
        }
        switch (request, update.status) {
        case (.status, _):
            outcome = .refreshed
        case (.clockIn, .working), (.clockOut, .clockedOut):
            outcome = .confirmed
        default:
            outcome = .failed(nil)
        }
    }
}

struct WatchClockMirror {
    static let complicationKind = "TimeKeenComplication"
    private static let updateKey = "WatchClockUpdate"
    private static let queueKey = "WatchClockQueue"
    private let userDefaults: UserDefaults?
    private var latest: WatchClockUpdate?
    private(set) var queue: WatchClockQueue
    private(set) var conflicts: [WatchClockRequest] = []

    var minuteInterval: Int { latest?.progress?.minuteInterval ?? 15 }
    var revision: UUID? { latest?.revision }

    // Show the selected time immediately, even when offline.
    // A phone refresh alone must never undo work still waiting on the Watch.
    var status: WatchClockUpdate.Status? {
        switch queue.actions.last {
        case .clockIn(let start, _): .working(start: start, deducted: 0)
        case .clockOut(let end, _): .clockedOut(end: end)
        default: latest?.status
        }
    }

    func progress(at now: Date) -> (today: TimeInterval, worked: TimeInterval, target: TimeInterval)? {
        guard let progress = latest?.progress else { return nil }
        var calendar = Calendar.current
        calendar.firstWeekday = progress.firstWeekday
        let day = calendar.dateInterval(of: .day, for: now)!
        let week = calendar.dateInterval(of: .weekOfYear, for: now)!
        var today = progress.savedByDay[day.start] ?? 0
        var worked = progress.savedByDay.reduce(0.0) { sum, item in
            sum + (week.start <= item.key && item.key < week.end ? item.value : 0)
        }

        var start: Date?
        var breaks = progress.legacyBreaks
        if case .working(let date, _) = latest?.status { start = date }
        func includeSession(until end: Date) {
            guard let start, start < end else { return }
            let session = DateInterval(start: start, end: end)
            today += session.intersection(with: day)?.excluding(breaks) ?? 0
            worked += session.intersection(with: week)?.excluding(breaks) ?? 0
        }

        // Acknowledged taps have already been removed from the queue and are
        // reflected in the same update's saved hours or running start.
        for action in queue.actions {
            switch action {
            case .clockIn(let date, let tap):
                start = tap != nil ? date : calendar.getRoundedDate(minuteInterval: progress.minuteInterval, from: date)
                breaks = []
            case .clockOut(let date, let tap):
                guard let from = start else { continue }
                let end = tap != nil ? date : calendar.roundedClockOut(at: date, start: from, minuteInterval: progress.minuteInterval)
                includeSession(until: end)
                start = nil
            case .status:
                break
            }
        }
        includeSession(until: now)
        return (today, worked, progress.target)
    }

    var syncError: String? {
        guard let receipt = latest?.receipt, receipt.id == queue.id,
              receipt.count == queue.offset, !queue.actions.isEmpty else { return nil }
        return receipt.error
    }

    init(userDefaults: UserDefaults? = nil) {
        self.userDefaults = userDefaults
        latest = userDefaults?.dictionary(forKey: Self.updateKey).flatMap(WatchClockUpdate.decode)
        let saved = userDefaults?.dictionary(forKey: Self.queueKey)
        queue = saved.flatMap(WatchClockQueue.decode) ?? WatchClockQueue()
        if let data = saved?["conflicts"] as? Data {
            conflicts = (try? JSONDecoder().decode([WatchClockRequest].self, from: data)) ?? []
        }
        if let receipt = latest?.receipt { acknowledge(receipt) }
    }

    // Save both lists together. Only the active queue travels to the phone.
    @discardableResult
    private func save() -> Bool {
        guard let userDefaults, let data = try? JSONEncoder().encode(conflicts) else { return false }
        var message = queue.message
        guard !message.isEmpty else { return false }
        message["conflicts"] = data
        userDefaults.set(message, forKey: Self.queueKey)
        return true
    }

    mutating func enqueue(_ action: WatchClockRequest) -> Bool {
        guard action != .status else { return false }
        let previous = queue
        queue.append(action, revision: latest?.revision)
        guard save() else {
            queue = previous
            return false
        }
        return true
    }

    private mutating func acknowledge(_ receipt: WatchClockReceipt) {
        guard receipt.id == queue.id, !queue.actions.isEmpty else { return }
        queue.acknowledge(receipt)
        if receipt.isConflict == true {
            // Retire the entire unsaved suffix. Its taps depend on the
            // rejected action, but future taps can use the phone's clock.
            conflicts += queue.actions
            queue = WatchClockQueue()
        }
    }

    mutating func discardConflicts() {
        conflicts = []
        save()
    }

    // Persist the capture time too, so a delayed background transfer cannot
    // replace a newer reply after the Watch app has been relaunched.
    @discardableResult
    mutating func apply(_ update: WatchClockUpdate) -> Bool {
        if let latest, update.capturedAt <= latest.capturedAt { return false }
        let wasWorking = status?.isWorking
        latest = update
        userDefaults?.set(update.message, forKey: Self.updateKey)
        if let receipt = update.receipt, receipt.id == queue.id {
            acknowledge(receipt)
            save()
        }
        return wasWorking != status?.isWorking
    }
}
