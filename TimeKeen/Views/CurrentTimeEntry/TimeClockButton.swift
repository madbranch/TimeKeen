import SwiftUI

struct TimeClockButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .title2) private var lineHeight: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title2, design: .rounded, weight: .semibold))
            .imageScale(.small)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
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
            .opacity(configuration.isPressed ? 0.7 : 1)
            .saturation(isEnabled ? 1 : 0)
    }
}

struct ClockActionButton<Label: View>: View {
    @Environment(TimeClockManager.self) private var clock
    @Environment(\.dateProvider) private var dateProvider
    @State private var choice: ClockTimeChoice?

    let action: WorkAction
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            choice = clock.timeChoice(for: action, now: dateProvider.now)
        } label: {
            label()
        }
        .sheet(item: $choice) { choice in
            ClockTimePicker(choice: choice)
        }
    }
}

struct ClockTimePicker: View {
    @Environment(TimeClockManager.self) private var clock
    @Environment(\.dateProvider) private var dateProvider
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Date
    @State private var error: TimeClockActionError?
    let choice: ClockTimeChoice

    init(choice: ClockTimeChoice) {
        self.choice = choice
        _selection = State(initialValue: choice.suggested)
    }

    var body: some View {
        let isStart = choice.start == nil
        let time = Formatting.startEndFormatter.string(from: selection)
        NavigationStack {
            VStack(spacing: 8) {
                IntervalDatePicker(selection: $selection, minuteInterval: choice.minuteInterval,
                                   minimumDate: choice.earliestEnd,
                                   displayedComponents: [.date, .hourAndMinute], style: .wheels)
                    .accessibilityIdentifier(isStart ? "ClockInDatePicker" : "ClockOutDatePicker")
                    .frame(maxHeight: .infinity)
                Button {
                    do {
                        try clock.confirm(choice, at: selection, now: dateProvider.now)
                        dismiss()
                    } catch {
                        self.error = error as? TimeClockActionError ?? .unavailable
                    }
                } label: {
                    if isStart {
                        Text("Clock In at \(time)")
                    } else {
                        Text("Clock Out at \(time)")
                    }
                }
                .buttonStyle(TimeClockButton())
                .accessibilityIdentifier("ConfirmClockButton")
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
            }
            .navigationTitle(isStart ? "Start Time" : "End Time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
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
        .presentationDetents([.height(382), .large])
    }
}
