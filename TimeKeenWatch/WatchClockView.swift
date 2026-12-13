import SwiftUI
import WidgetKit

struct WatchClockView: View {
    @Environment(\.scenePhase) private var scenePhase
    let clock: WatchClockClient

    var body: some View {
        VStack(spacing: 10) {
            switch clock.status {
            case .clockedOut(let end):
                if let end {
                    Text("Clocked out at \(Formatting.startEndFormatter.string(from: end))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button("Clock In") { clock.send(.clockIn(.now)) }
            case .working(let start, let deducted):
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let duration = max(0, start.distance(to: context.date) - deducted)
                    Text(Formatting.timeIntervalFormatter.string(from: duration) ?? "00:00")
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .monospacedDigit()
                }
                Text("Clocked in at \(Formatting.startEndFormatter.string(from: start))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Clock Out") { clock.send(.clockOut(.now)) }
            case nil where clock.isRefreshing:
                ProgressView()
            case .unavailable:
                Text(TimeClockActionError.unavailable.localizedDescription)
                Button("Try Again") { clock.activate() }
            case nil:
                Text("Connect to your iPhone to check the clock.")
                Button("Try Again") { clock.activate() }
            }

            if clock.isProcessing { ProgressView() }
        }
        .buttonStyle(.borderedProminent)
        .disabled(clock.isProcessing)
        .scenePadding()
        .onAppear {
            // Replace a cached placeholder even if the clock state hasn't changed.
            WidgetCenter.shared.reloadTimelines(ofKind: WatchClockMirror.complicationKind)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { clock.activate() }
        }
        .alert("Clock Error", isPresented: Binding(
            get: { clock.errorMessage != nil },
            set: { if !$0 { clock.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(clock.errorMessage ?? "")
        }
    }
}
