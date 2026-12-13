import Combine
import SwiftData
import SwiftUI

struct CurrentTimeEntryView: View {
    @Environment(TimeClockManager.self) private var clock
    @Environment(\.dateProvider) private var dateProvider
    @AppStorage(SharedData.Keys.notes.rawValue, store: SharedData.userDefaults) private var notes = ""
    @State private var payPeriod: ClosedRange<Date> = Date.now...Date.now
    @AppStorage(SharedData.Keys.payPeriodSchedule.rawValue, store: SharedData.userDefaults) var payPeriodSchedule = PayPeriodSchedule.Weekly
    @AppStorage(SharedData.Keys.endOfLastPayPeriod.rawValue, store: SharedData.userDefaults) var endOfLastPayPeriod = Calendar.current.date(from: DateComponents(year: 2024, month: 07, day: 21))!
    @FocusState private var isEditingNotes: Bool
    let navigate: (ClosedRange<Date>) -> Void
    private static let bigButtonPadding: CGFloat = 35
    
    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    var body: some View {
        VStack {
            switch clock.snapshot.clockInState {
            case .clockedOut:
                Button {
                    clock.handle(.clockIn, at: dateProvider.now)
                } label: {
                    Text("Clock In")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                }
                .buttonStyle(TimeClockButton())
                .padding(CurrentTimeEntryView.bigButtonPadding)
                .disabled(!clock.snapshot.canClockIn)
                .accessibilityIdentifier("ClockInButton")
                if let id = clock.snapshot.lastClockOutID {
                    LastClockOutButton(id: id)
                }
            case .clockedInWorking:
                Text(Formatting.timeIntervalFormatter.string(from: clock.clockInDuration) ?? "")
                    .contentTransition(.numericText(value: clock.clockInDuration))
                    .foregroundStyle(clock.snapshot.sinceClockIn < 0 ? .secondary : .primary)
                    .font(.system(size: 1000, design: .rounded))
                    .minimumScaleFactor(0.005)
                    .lineLimit(1)
                    .frame(maxHeight: 300)
                    .accessibilityIdentifier("ClockInDurationText")
                if let start = clock.snapshot.clockInDate {
                    ClockTimeButton(action: .clockIn, date: start) { original, corrected in
                        try clock.editStart(from: original, to: corrected, now: dateProvider.now)
                    }
                }
                Button {
                    clock.handle(.clockOut, at: dateProvider.now)
                } label: {
                    Text("Clock Out")
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(TimeClockButton())
                .padding()
                .accessibilityIdentifier("ClockOutButton")
                TextField("Notes", text: $notes)
                    .padding()
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .focused($isEditingNotes)
            case .clockedInTakingABreak:
                Text(TimeClockActionError.unavailable.localizedDescription)
            }
            if !isEditingNotes || clock.snapshot.canClockIn {
                TimeSheetOnTheClockView(payPeriod: payPeriod, clockInDuration: clock.clockInDuration)
                    .padding()
                    .onTapGesture {
                        navigate(payPeriod)
                    }
                    .accessibilityIdentifier("OnTheClockViewButton")
            }
        }
        .sensoryFeedback(trigger: clock.snapshot.clockInState) { old, new in
            return switch new {
            case .clockedOut: .success
            case .clockedInWorking: old == .clockedOut ? .impact : nil
            case .clockedInTakingABreak: nil
            }
        }
        .onAppear {
            clock.refresh(at: dateProvider.now)
            updatePayPeriod()
        }
        .onReceive(timer) { _ in
            withAnimation {
                updatePayPeriod()
                clock.refresh(at: dateProvider.now)
            }
        }
        .clockErrorAlert(clock)
    }

    private func updatePayPeriod() {
        payPeriod = dateProvider.now.getPayPeriod(schedule: payPeriodSchedule, periodEnd: endOfLastPayPeriod)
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
            return date > now ? "Clocking in at \(time)..." : "Clocked in at \(time)"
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
                .padding()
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
