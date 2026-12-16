import SwiftUI
import WidgetKit

struct WatchClockView: View {
    @Environment(\.dateProvider) private var dateProvider
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choice: ClockTimeChoice?
    @State private var dismissingPicker = false
    @State private var showProgress = false
    @State private var showingPending = false
    @State private var confirmingDiscard = false
    @State private var detailsPosition = ScrollPosition(edge: .top)
    let clock: WatchClockClient

    // A fast reply can arrive while the sheet still covers the clock button.
    private var visibleConfirmation: WatchClockUpdate? {
        dismissingPicker ? nil : clock.confirmation
    }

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
                ViewThatFits(in: .vertical) {
                    details
                    ScrollView { details }
                        .scrollPosition($detailsPosition)
                        .onChange(of: isWorking) {
                            // VoiceOver may have scrolled to the week before the tap.
                            detailsPosition.scrollTo(edge: .top)
                        }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(animation, value: isWorking)

                clockButton(isWorking: isWorking)
                    .layoutPriority(1)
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
        .scenePadding(.horizontal)
        .padding(.bottom, 8)
        .ignoresSafeArea(edges: .bottom)
        .sheet(item: $choice, onDismiss: { dismissingPicker = false }) { choice in
            WatchTimePicker(choice: choice) { selection in
                dismissingPicker = true
                self.choice = nil
                clock.confirm(choice, at: selection, now: dateProvider.now)
            }
        }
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
        .sensoryFeedback(.success, trigger: visibleConfirmation) { _, new in
            new != nil
        }
        .task(id: clock.isProcessing) {
            showProgress = false
            guard clock.isProcessing else { return }
            // Fast replies can fade straight to the confirmation.
            try? await Task.sleep(for: .milliseconds(180))
            if !Task.isCancelled { showProgress = true }
        }
        .task(id: visibleConfirmation) {
            guard visibleConfirmation != nil else { return }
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

    private var details: some View {
        VStack(spacing: 2) {
            ZStack { clockDetails }
            syncButton
            TimelineView(.everyMinute) { _ in
                if let progress = clock.progress(at: dateProvider.now) {
                    progressDetails(today: progress.today, worked: progress.worked, target: progress.target)
                }
            }
        }
    }

    private func progressDetails(today: TimeInterval, worked: TimeInterval, target: TimeInterval) -> some View {
        func minutes(_ seconds: TimeInterval) -> Duration { .seconds(Int(seconds / 60) * 60) }
        func time(_ seconds: TimeInterval) -> String { minutes(seconds).formatted(.time(pattern: .hourMinute)) }

        return VStack(spacing: 1) {
            progressRow("Today", value: time(today))
                .accessibilityValue(today.clockText(width: .wide))
            progressRow("Week", value: "\(time(worked)) / \(time(target))")
                .accessibilityValue("\(worked.clockText(width: .wide)) of \(target.clockText(width: .wide))")
            WeeklyProgressBar(fraction: min(1, worked / target),
                              holding: dismissingPicker || clock.isProcessing,
                              confirmedClockOut: visibleConfirmation?.status.isWorking == false,
                              fill: .tint)
                .frame(height: 4)
        }
        .font(.footnote)
        .monospacedDigit()
    }

    private var needsSyncReview: Bool {
        !clock.conflicts.isEmpty || !clock.pendingActions.isEmpty
    }

    private func progressRow(_ label: LocalizedStringKey, value: String) -> some View {
        let title = Text(label).foregroundStyle(.secondary)
        let amount = Text(value).fontWeight(.medium)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                title
                Spacer(minLength: 0)
                amount
            }
            VStack(spacing: 0) {
                title
                amount
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
    }

    @ViewBuilder
    private var syncButton: some View {
        if needsSyncReview {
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
            case .clockIn(let start, _):
                Text("Clocked in at \(Formatting.startEndWithDateFormatter.string(from: start))")
            case .clockOut(let end, _):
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
            VStack(spacing: 0) {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let duration = max(0, start.distance(to: dateProvider.now) - deducted)
                    Text(Formatting.timeIntervalFormatter.string(from: duration) ?? "00:00")
                        .font(.system(needsSyncReview ? .headline : .title2, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .accessibilityLabel("Current session · \(duration.clockText(width: .wide))")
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
        let confirmed = visibleConfirmation != nil
        let loading = clock.isProcessing && showProgress
        let busy = dismissingPicker || clock.isProcessing || confirmed
        return Button {
            guard !busy else { return }
            choice = clock.timeChoice(now: dateProvider.now)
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
                            Label {
                                Text(isWorking ? "Clocked in" : "Clocked out")
                            } icon: {
                                ClockCheckmark()
                            }
                            .foregroundStyle(.black)
                            .transition(reduceMotion ? .identity : .opacity)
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

private struct WatchTimePicker: View {
    @Environment(\.dismiss) private var dismiss
    let choice: ClockTimeChoice
    let confirm: (Date) -> Void
    @State private var offset = 0

    var body: some View {
        let isStart = choice.start == nil
        let step = TimeInterval(choice.minuteInterval * 60)
        let day = 24 * 60 / choice.minuteInterval
        let first = choice.earliestEnd.map { Int($0.timeIntervalSince(choice.suggested) / step) } ?? -day
        let selection = choice.suggested + Double(offset) * step
        NavigationStack {
            VStack(spacing: 4) {
                Picker(isStart ? "Start Time" : "End Time", selection: $offset) {
                    ForEach(max(-day, first)...day, id: \.self) { index in
                        Text(choice.suggested + Double(index) * step, style: .time)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                }
                .labelsHidden()
                .pickerStyle(.wheel)
                .accessibilityIdentifier("ClockTimePicker")

                Button(isStart ? "Clock In" : "Clock Out") { confirm(selection) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("ConfirmClockButton")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .scenePadding(.horizontal)
            .padding(.bottom, 8)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(selection.formatted(.dateTime.month().day()))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
    }
}
