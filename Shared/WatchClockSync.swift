import Foundation

// Keep the original Watch clock-out message compatible during paired upgrades.
enum WatchClockRequest: Equatable, Sendable {
    case status
    case clockIn(Date)
    case clockOut(Date)

    var message: [String: Any] {
        switch self {
        case .status: ["action": "status"]
        case .clockIn(let date): ["action": "clockIn", "timestamp": date.timeIntervalSince1970]
        case .clockOut(let date): ["action": "clockOut", "timestamp": date.timeIntervalSince1970]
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
        switch action {
        case "clockIn": self = .clockIn(date)
        case "clockOut": self = .clockOut(date)
        default: return nil
        }
    }
}

struct WatchClockUpdate: Codable, Equatable, Sendable {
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
    private let userDefaults: UserDefaults?
    private var latest: WatchClockUpdate?
    var status: WatchClockUpdate.Status? { latest?.status }

    init(userDefaults: UserDefaults? = nil) {
        self.userDefaults = userDefaults
        latest = userDefaults?.dictionary(forKey: Self.updateKey).flatMap(WatchClockUpdate.decode)
    }

    // Persist the capture time too, so a delayed background transfer cannot
    // replace a newer reply after the Watch app has been relaunched.
    @discardableResult
    mutating func apply(_ update: WatchClockUpdate) -> Bool {
        if let latest, update.capturedAt <= latest.capturedAt { return false }
        let needsReload = status?.isWorking != update.status.isWorking
        latest = update
        userDefaults?.set(update.message, forKey: Self.updateKey)
        return needsReload
    }
}
