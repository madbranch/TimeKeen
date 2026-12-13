import Foundation

extension BreakEntry {
    var interval: TimeInterval {
        return start.distance(to: end)
    }

    var dateInterval: DateInterval {
        DateInterval(start: start, duration: max(0, interval))
    }
}
