import SwiftUI

@main
struct TimeKeenWatchApp: App {
    private let clock = WatchClockClient()

    var body: some Scene {
        WindowGroup {
            WatchClockView(clock: clock)
        }
        .backgroundTask(.watchConnectivity) { [clock] in
            await clock.receiveBackgroundUpdates()
        }
    }
}

