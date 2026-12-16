import AVFAudio
import SwiftUI

struct TimeClockButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var lineHeight: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title2, design: .rounded, weight: .semibold))
            .imageScale(.small)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.35)
            // Keep the same tap position when only the longer action needs to scale.
            .frame(minHeight: lineHeight)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(
                LinearGradient(colors: [ColorPalette.primary.color, Color(red: 0.06, green: 0.40, blue: 0.50)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Capsule()
            )
            .contentShape(.capsule)
            .shadow(color: ColorPalette.primary.color.opacity(0.18), radius: 8, y: 4)
            .opacity(configuration.isPressed ? 0.87 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.982 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .saturation(isEnabled ? 1 : 0)
    }
}

extension EnvironmentValues {
    @Entry var showingClockOutConfirmation: Binding<Bool> = .constant(false)
}

enum ClockChime {
    // Activating the audio session can take longer than the picker transition.
    @concurrent
    static func player(for action: WorkAction) async throws -> sending AVAudioPlayer {
        let name = action == .clockIn ? "ClockIn" : "ClockOut"
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else {
            throw CocoaError(.fileNoSuchFile)
        }
        // Honour Silent Mode and let music or podcasts continue playing.
        try AVAudioSession.sharedInstance().setCategory(.ambient)
        let player = try AVAudioPlayer(contentsOf: url)
        player.prepareToPlay()
        return player
    }
}

struct ClockTimePicker: View {
    @Environment(TimeClockManager.self) private var clock
    @Environment(\.dateProvider) private var dateProvider
    @Environment(\.dismiss) private var dismiss
    @Environment(\.showingClockOutConfirmation) private var showingClockOutConfirmation
    @State private var chime: AVAudioPlayer?
    @State private var recorded: Date?
    @State private var selection: Date
    @State private var error: TimeClockActionError?
    let choice: ClockTimeChoice

    init(choice: ClockTimeChoice) {
        self.choice = choice
        _selection = State(initialValue: choice.suggested)
    }

    var body: some View {
        let isStart = choice.start == nil
        let time = Formatting.startEndFormatter.string(from: recorded ?? selection)
        let confirmed = recorded != nil
        let receipt: LocalizedStringResource = isStart ? "Clocked in at \(time)" : "Clocked out at \(time)"
        NavigationStack {
            VStack(spacing: 8) {
                IntervalDatePicker(selection: $selection, minuteInterval: choice.minuteInterval,
                                   minimumDate: choice.earliestEnd,
                                   displayedComponents: [.date, .hourAndMinute], style: .wheels)
                    .accessibilityIdentifier(isStart ? "ClockInDatePicker" : "ClockOutDatePicker")
                    .frame(maxHeight: .infinity)
                    .allowsHitTesting(!confirmed)
                    .accessibilityHidden(confirmed)
                Button {
                    guard !confirmed else { return }
                    do {
                        try clock.confirm(choice, at: selection, now: dateProvider.now)
                        recorded = selection
                        if !isStart { showingClockOutConfirmation.wrappedValue = true }
                        AccessibilityNotification.Announcement(String(localized: receipt)).post()
                    } catch {
                        self.error = error as? TimeClockActionError ?? .unavailable
                    }
                } label: {
                    if confirmed {
                        HStack(spacing: 10) {
                            ClockCheckmark()
                            Text(receipt)
                        }
                        .accessibilityElement(children: .combine)
                    } else if isStart {
                        Text("Clock In at \(time)")
                    } else {
                        Text("Clock Out at \(time)")
                    }
                }
                .buttonStyle(TimeClockButton())
                .animation(.easeOut(duration: 0.1), value: confirmed)
                .allowsHitTesting(!confirmed)
                .accessibilityRemoveTraits(confirmed ? .isButton : [])
                .accessibilityIdentifier(confirmed ? "ClockConfirmation" : "ConfirmClockButton")
                .sensoryFeedback(isStart ? .impact : .success, trigger: confirmed) { _, new in new }
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
            }
            .navigationTitle(isStart ? "Start Time" : "End Time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .disabled(confirmed)
                }
            }
            .alert("Clock Error", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) {
                    if error == .sessionChanged { dismiss() }
                }
            } message: {
                Text(error?.localizedDescription ?? "")
            }
        }
        .task {
            chime = try? await ClockChime.player(for: isStart ? .clockIn : .clockOut)
        }
        .onChange(of: confirmed && chime != nil) { _, ready in
            if ready { chime?.play() }
        }
        .task(id: confirmed) {
            guard confirmed else { return }
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { dismiss() }
        }
        .onDisappear {
            if confirmed && !isStart { showingClockOutConfirmation.wrappedValue = false }
        }
        .presentationDetents([.height(382), .large])
    }
}
