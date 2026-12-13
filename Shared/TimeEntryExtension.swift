import Foundation

extension TimeEntry {
    var interval: TimeInterval {
        return start.distance(to: end)
    }
    
    var onBreak: TimeInterval {
        return breaks.reduce(TimeInterval()) { $0 + $1.interval }
    }
    
    // Edits must keep any legacy deductions inside the recorded interval.
    var latestStart: Date {
        breaks.map(\.start).min() ?? end
    }

    var earliestEnd: Date {
        breaks.map(\.end).max() ?? start
    }

    var onTheClock: TimeInterval {
        return interval - onBreak
    }
}

extension Array where Element == TimeEntry {
    var totalOnTheClock: TimeInterval {
        reduce(.zero) { $0 + $1.onTheClock }
    }
}
