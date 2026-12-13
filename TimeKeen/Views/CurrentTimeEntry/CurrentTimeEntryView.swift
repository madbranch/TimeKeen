import AppIntents
import SwiftData
import SwiftUI

struct CurrentTimeEntryView: View {
    static let showSiriTipKey = "ShowClockSiriTip"

    @Environment(TimeClockManager.self) private var clock
    @Environment(\.dateProvider) private var dateProvider
    @AppStorage(SharedData.Keys.notes.rawValue, store: SharedData.userDefaults) private var notes = ""
    @AppStorage(showSiriTipKey) private var showSiriTip = true
    let now: Date
    let workWeek: Calendar
    let navigate: () -> Void
    let showSettings: () -> Void

    private var working: Bool { clock.snapshot.clockInState == .clockedInWorking }

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geometry in
                let spacing: CGFloat = geometry.size.height < 420 ? 8 : 20
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: spacing)
                        TimeSheetOnTheClockView(now: now, calendar: workWeek, navigate: navigate,
                                                showSettings: showSettings)
                        Spacer(minLength: spacing)
                        sessionDetails
                        Spacer(minLength: spacing)
                        if showSiriTip {
                            if clock.snapshot.canClockIn {
                                SiriTipView(intent: ClockIn(), isVisible: $showSiriTip)
                            } else if clock.snapshot.canClockOut {
                                SiriTipView(intent: ClockOut(), isVisible: $showSiriTip)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }

            if working {
                TextField("Notes", text: $notes)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 50)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
                    .submitLabel(.done)
            }

            Button {
                clock.handle(working ? .clockOut : .clockIn, at: dateProvider.now)
            } label: {
                if working {
                    Label("Clock Out", systemImage: "stop.fill")
                } else {
                    Label("Clock In", systemImage: "play.fill")
                }
            }
            .buttonStyle(TimeClockButton())
            .disabled(working ? !clock.snapshot.canClockOut : !clock.snapshot.canClockIn)
            .accessibilityIdentifier(working ? "ClockOutButton" : "ClockInButton")
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    if working {
                        Circle().frame(width: 8, height: 8)
                        Text("Clocked in")
                    } else {
                        Text("Clocked out")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
            }
        }
        .sensoryFeedback(trigger: clock.snapshot.clockInState) { old, new in
            return switch new {
            case .clockedOut: .success
            case .clockedInWorking: old == .clockedOut ? .impact : nil
            case .clockedInTakingABreak: nil
            }
        }
        .clockErrorAlert(clock)
    }

    @ViewBuilder
    private var sessionDetails: some View {
        switch clock.snapshot.clockInState {
        case .clockedOut:
            if let id = clock.snapshot.lastClockOutID {
                LastClockOutButton(id: id)
            }
        case .clockedInWorking:
            VStack(spacing: 2) {
                Text("Current session · \(clock.clockInDuration.clockText)")
                    .font(.headline)
                    .monospacedDigit()
                    .accessibilityLabel("Current session · \(clock.clockInDuration.clockText(width: .wide))")
                    .accessibilityIdentifier("ClockInDurationText")
                if let start = clock.snapshot.clockInDate {
                    ClockTimeButton(action: .clockIn, date: start) { original, corrected in
                        try clock.editStart(from: original, to: corrected, now: dateProvider.now)
                    }
                }
            }
        case .clockedInTakingABreak:
            Text(TimeClockActionError.unavailable.localizedDescription)
        }
    }
}

private struct LastClockOutButton: View {
    @Environment(TimeClockManager.self) private var clock
    @Query private var entries: [TimeEntry]

    init(id: PersistentIdentifier) {
        _entries = Query(filter: #Predicate<TimeEntry> { $0.persistentModelID == id })
    }

    var body: some View {
        if let entry = entries.first {
            ClockTimeButton(action: .clockOut, date: entry.end) { original, corrected in
                try clock.editEnd(of: entry, from: original, to: corrected)
            }
        }
    }
}

private struct ClockTimeButton: View {
    @Environment(\.dateProvider) private var dateProvider
    @AppStorage(SharedData.Keys.minuteInterval.rawValue, store: SharedData.userDefaults) private var minuteInterval = 15
    @State private var isEditing = false
    @State private var original = Date.now
    @State private var draft = Date.now
    @State private var errorMessage: String?

    let action: WorkAction
    let date: Date
    let save: (Date, Date) throws -> Void

    private var isStart: Bool { action == .clockIn }
    private var editTitle: LocalizedStringKey { isStart ? "Edit Start Time" : "Edit End Time" }

    private var label: LocalizedStringKey {
        let now = dateProvider.now
        let today = Calendar.current.isDate(date, inSameDayAs: now)
        let formatter = today ? Formatting.startEndFormatter : Formatting.startEndWithDateFormatter
        let time = formatter.string(from: date)
        if isStart {
            return date > now ? "Clocking in at \(time)..." : "Started at \(time)"
        }
        return "Clocked out at \(time)"
    }

    var body: some View {
        Button {
            original = date
            draft = date
            isEditing = true
        } label: {
            Label(label, systemImage: "pencil")
                .frame(minHeight: 44)
        }
        .accessibilityHint(Text(editTitle))
        .accessibilityIdentifier(isStart ? "EditStartButton" : "EditEndButton")
        .sheet(isPresented: $isEditing) {
            NavigationStack {
                IntervalDatePicker(selection: $draft, minuteInterval: minuteInterval,
                                   displayedComponents: [.date, .hourAndMinute], style: .wheels)
                    .accessibilityIdentifier(isStart ? "ClockInDatePicker" : "ClockOutDatePicker")
                    .navigationTitle(editTitle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                do {
                                    try save(original, draft)
                                    isEditing = false
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                            .disabled(draft == original)
                            .accessibilityIdentifier(isStart ? "SaveStartButton" : "SaveEndButton")
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", role: .cancel) { isEditing = false }
                        }
                    }
                    .alert("Clock Error", isPresented: Binding(
                        get: { errorMessage != nil },
                        set: { if !$0 { errorMessage = nil } }
                    )) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text(errorMessage ?? "")
                    }
            }
            .presentationDetents([.medium])
        }
    }
}
