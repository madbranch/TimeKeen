import Foundation
import SwiftUI

protocol DateProvider: Sendable {
    var now: Date { get }
}

final class RealDateProvider: DateProvider {
    var now: Date {
        Date.now
    }
}

final class FakeDateProvider: DateProvider {
    let now: Date

    init(hour: Int = 9, minute: Int = 41) {
        let components = DateComponents(year: 2024, month: 9, day: 11, hour: hour, minute: minute)
        now = Calendar.current.date(from: components)!
    }
}

// The walkthrough uses normal persistence and WatchConnectivity, without the
// seeded entries or preference resets used by the screenshot tests.
let appDateProvider: DateProvider = {
#if DEBUG && targetEnvironment(simulator)
    if let time = UserDefaults.standard.string(forKey: "TimeKeenWalkthroughTime") {
        let parts = time.split(separator: ":")
        if parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
           (0..<24).contains(hour), (0..<60).contains(minute) {
            return FakeDateProvider(hour: hour, minute: minute)
        }
    }
#endif
    return RealDateProvider()
}()

private struct DateProviderKey: EnvironmentKey {
    static let defaultValue = appDateProvider
}

extension EnvironmentValues {
    var dateProvider: DateProvider {
        get { self[DateProviderKey.self] }
        set { self[DateProviderKey.self] = newValue }
    }
}

extension View {
    func dateProvider(_ dateProvider: DateProvider) -> some View {
        environment(\.dateProvider, dateProvider)
    }
}
