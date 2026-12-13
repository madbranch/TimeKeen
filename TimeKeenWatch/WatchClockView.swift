import SwiftUI
import WidgetKit

struct WatchClockView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showProgress = false
    @State private var showingPending = false
    @State private var confirmingDiscard = false
    let clock: WatchClockClient

    private var animation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.22)
    }

    // Let the old text mostly clear before the incoming text becomes legible.
    private var fade: AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.14).delay(0.08)),
            removal: .opacity.animation(.easeIn(duration: 0.11))
        )
    }

    var body: some View {
        VStack(spacing: 4) {
            if let isWorking = clock.status?.isWorking {
                VStack(spacing: 4) {
                    ZStack { clockDetails }
                    syncButton
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(animation, value: isWorking)

                clockButton(isWorking: isWorking)
                    .padding(.bottom, 6)
            } else if clock.status == nil && clock.isRefreshing {
                ProgressView()
            } else {
                if clock.status == .unavailable {
                    Text(TimeClockActionError.unavailable.localizedDescription)
                } else {
                    Text("Connect to your iPhone to check the clock.")
                }
                syncButton
                Button("Try Again") { clock.activate() }
                    .disabled(clock.isProcessing)
            }
        }
        .buttonStyle(.borderedProminent)
        .scenePadding()
        .sheet(isPresented: $showingPending) {
            NavigationStack {
                List {
                    if !clock.conflicts.isEmpty {
                        Section {
                            Text(WatchClockReceipt.conflictMessage).foregroundStyle(.orange)
                            taps(clock.conflicts)
                            Button("Discard Watch Taps", role: .destructive) { confirmingDiscard = true }
                                .confirmationDialog("Keep the iPhone clock and discard only the conflicting taps?",
                                                    isPresented: $confirmingDiscard, titleVisibility: .visible) {
                                    Button("Discard Watch Taps", role: .destructive) { clock.discardConflicts() }
                                }
                        }
                    }
                    if !clock.pendingActions.isEmpty {
                        Section {
                            if let error = clock.syncError {
                                Text(error).foregroundStyle(.orange)
                                Button("Try Again") { clock.activate() }
                            }
                            taps(clock.pendingActions)
                        } header: {
                            if !clock.conflicts.isEmpty { Text("Waiting to sync") }
                        }
                    }
                }
                .navigationTitle(clock.conflicts.isEmpty ? "Waiting to sync" : "Review Conflict")
            }
        }
        .onChange(of: clock.conflicts) { _, _ in confirmingDiscard = false }
        .onChange(of: clock.pendingActions.isEmpty && clock.conflicts.isEmpty) { _, empty in
            if empty { showingPending = false }
        }
        .sensoryFeedback(.success, trigger: clock.confirmation) { _, new in
            new != nil
        }
        .task(id: clock.isProcessing) {
            showProgress = false
            guard clock.isProcessing else { return }
            // Fast replies can fade straight to the confirmation.
            try? await Task.sleep(for: .milliseconds(180))
            if !Task.isCancelled { showProgress = true }
        }
        .task(id: clock.confirmation) {
            guard clock.confirmation != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { clock.confirmation = nil }
        }
        .onAppear {
            // Replace a cached placeholder even if the clock state hasn't changed.
            WidgetCenter.shared.reloadTimelines(ofKind: WatchClockMirror.complicationKind)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { clock.activate() }
            if phase == .background { clock.enterBackground() }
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

    @ViewBuilder
    private var syncButton: some View {
        if !clock.conflicts.isEmpty || !clock.pendingActions.isEmpty {
            Button {
                showingPending = true
            } label: {
                if !clock.conflicts.isEmpty {
                    Label("Review Conflict", systemImage: "exclamationmark.triangle")
                } else {
                    Label("\(clock.pendingActions.count) pending",
                          systemImage: clock.syncError == nil ? "arrow.triangle.2.circlepath" : "exclamationmark.triangle")
                }
            }
            .font(.footnote)
            .foregroundStyle(.orange)
            .buttonStyle(.plain)
        }
    }

    private func taps(_ actions: [WatchClockRequest]) -> some View {
        ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
            switch action {
            case .clockIn(let start):
                Text("Clocked in at \(Formatting.startEndWithDateFormatter.string(from: start))")
            case .clockOut(let end):
                Text("Clocked out at \(Formatting.startEndWithDateFormatter.string(from: end))")
            case .status:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var clockDetails: some View {
        switch clock.status {
        case .working(let start, let deducted):
            VStack(spacing: 6) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let duration = max(0, start.distance(to: context.date) - deducted)
                    Text(Formatting.timeIntervalFormatter.string(from: duration) ?? "00:00")
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .monospacedDigit()
                }
                Text("Clocked in at \(Formatting.startEndFormatter.string(from: start))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .transition(fade)
        case .clockedOut(let end):
            Group {
                if let end {
                    Text("Clocked out at \(Formatting.startEndFormatter.string(from: end))")
                } else {
                    Text("Clocked out")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .transition(fade)
        default:
            EmptyView()
        }
    }

    private func clockButton(isWorking: Bool) -> some View {
        let confirmed = clock.confirmation != nil
        let loading = clock.isProcessing && showProgress
        let busy = clock.isProcessing || confirmed
        return Button {
            guard !busy else { return }
            clock.send(isWorking ? .clockOut(.now) : .clockIn(.now))
        } label: {
            // Reserve one line regardless of the spinner or checkmark size.
            Text("Clock In")
                .hidden()
                .frame(maxWidth: .infinity)
                .overlay {
                    ZStack {
                        if loading {
                            ProgressView()
                                .tint(.white)
                                .transition(fade)
                        } else if confirmed {
                            Label(isWorking ? "Clocked in" : "Clocked out", systemImage: "checkmark")
                                .foregroundStyle(.black)
                                .imageScale(.small)
                                .transition(fade)
                        } else {
                            Text(isWorking ? "Clock Out" : "Clock In")
                                .id(isWorking)
                                .transition(fade)
                        }
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .tint(confirmed ? .green : .accentColor)
        .allowsHitTesting(!busy)
        .accessibilityRemoveTraits(busy ? .isButton : [])
        .animation(animation, value: loading)
        .animation(animation, value: confirmed)
        .animation(animation, value: isWorking)
    }
}
