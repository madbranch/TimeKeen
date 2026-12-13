import Combine
import SwiftUI
import SwiftData

struct CurrentTimeEntryView: View {
    var quickActionProvider: QuickActionProvider
    
    @Environment(\.modelContext) private var context
    @Environment(\.dateProvider) private var dateProvider
    @State private var timeClockManager = TimeClockManager()
    
    @State private var payPeriod: ClosedRange<Date> = Date.now...Date.now
    @State private var isClockingIn = false
    @State private var isClockingOut = false

    @AppStorage(SharedData.Keys.payPeriodSchedule.rawValue, store: SharedData.userDefaults) var payPeriodSchedule = PayPeriodSchedule.Weekly
    @AppStorage(SharedData.Keys.endOfLastPayPeriod.rawValue, store: SharedData.userDefaults) var endOfLastPayPeriod = Calendar.current.date(from: DateComponents(year: 2024, month: 07, day: 21))!
    @FocusState private var isEditingNotes: Bool
    @State private var isOntheClockTimeVisible = true
    private let navigate: (ClosedRange<Date>) -> Void
    private static let bigButtonPadding: CGFloat = 35
    
    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    init(quickActionProvider: QuickActionProvider, navigate: @escaping (ClosedRange<Date>) -> Void) {
        self.quickActionProvider = quickActionProvider
        self.navigate = navigate
    }
    
    var body: some View {
        VStack {
            switch timeClockManager.clockInState {
            case .clockedOut:
                Button {
                    timeClockManager.clockInDate = timeClockManager.getRoundedNow()
                    timeClockManager.notes = ""
                    isClockingIn = true
                } label: {
                    Text("Clock In...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                }
                .buttonStyle(TimeClockButton())
                .padding(CurrentTimeEntryView.bigButtonPadding)
                .accessibilityIdentifier("ClockInButton")
            case .clockedInWorking:
                Text(Formatting.timeIntervalFormatter.string(from: max(timeClockManager.clockInDuration, TimeInterval())) ?? "")
                    .contentTransition(.numericText(value: timeClockManager.clockInDuration))
                    .foregroundStyle(timeClockManager.clockInDuration < 0 ? .secondary : .primary)
                    .font(.system(size: 1000, design: .rounded))
                    .minimumScaleFactor(0.005)
                    .lineLimit(1)
                    .frame(maxHeight: 300)
                    .accessibilityIdentifier("ClockInDurationText")
                Text(timeClockManager.sinceClockIn < 0 ? "Clocking in at \(Formatting.startEndFormatter.string(from: timeClockManager.clockInDate))..." : "Clocked in at \(Formatting.startEndFormatter.string(from: timeClockManager.clockInDate))")
                    .padding()
                Button {
                    isClockingOut = timeClockManager.startClockingOut()
                } label: {
                    Text("Clock Out...")
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(TimeClockButton())
                .padding()
                .accessibilityIdentifier("ClockOutButton")
                TextField("Notes", text: $timeClockManager.notes)
                    .padding()
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .focused($isEditingNotes)
                    .onChange(of: isEditingNotes) { _, newValue in
                        withAnimation {
                            isOntheClockTimeVisible = !newValue
                        }
                    }
            case .clockedInTakingABreak:
                Text(TimeClockActionError.unavailable.localizedDescription)
            }
            if isOntheClockTimeVisible {
                TimeSheetOnTheClockView(payPeriod: payPeriod, clockInDuration: timeClockManager.clockInDuration)
                    .padding()
                    .onTapGesture {
                        navigate(payPeriod)
                    }
                    .accessibilityIdentifier("OnTheClockViewButton")
            }
        }
        .onChange(of: quickActionProvider.quickAction) { _, _ in
            handleQuickAction()
        }
        .sensoryFeedback(trigger: timeClockManager.clockInState) { old, new in
            return switch new {
            case .clockedOut: .success
            case .clockedInWorking: old == .clockedOut ? .impact : nil
            case .clockedInTakingABreak: nil
            }
        }
        .onAppear {
            timeClockManager.dateProvider = dateProvider
            timeClockManager.modelContextInsert = { context.insert($0) }
            timeClockManager.updateClockInDuration()
            // We make sure not to rely on waiting for the first time tick.
            updatePayPeriod()
            handleQuickAction()
        }
        .onReceive(timer) { _ in
            withAnimation {
                updatePayPeriod()
                timeClockManager.updateClockInDuration()
            }
        }
        .sheet(isPresented: $isClockingIn) { [minuteInterval = timeClockManager.minuteInterval] in
            NavigationStack {
                IntervalDatePicker(selection: $timeClockManager.clockInDate, minuteInterval: minuteInterval, displayedComponents: [.date, .hourAndMinute], style: .wheels)
                    .accessibilityIdentifier("ClockInDatePicker")
                    .navigationTitle("Clock In")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Start") {
                                timeClockManager.clockIn(at: timeClockManager.clockInDate)
                                isClockingIn = false
                            }
                            .accessibilityIdentifier("ClockInStartButton")
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", role: .cancel) {
                                isClockingIn = false
                            }
                        }
                    }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $isClockingOut) { [minClockOutDate = timeClockManager.minClockOutDate, minuteInterval = timeClockManager.minuteInterval] in
            NavigationStack {
                IntervalDatePicker(selection: $timeClockManager.clockOutDate, minuteInterval: minuteInterval, in: minClockOutDate..., displayedComponents: [.date, .hourAndMinute], style: .wheels)
                    .accessibilityIdentifier("ClockOutDatePicker")
                    .navigationTitle("Clock Out")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Stop") {
                                timeClockManager.clockOut(at: timeClockManager.clockOutDate, notes: timeClockManager.notes)
                                isClockingOut = false
                            }
                            .accessibilityIdentifier("ClockOutStopButton")
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", role: .cancel) {
                                isClockingOut = false
                            }
                        }
                    }
            }
            .presentationDetents([.medium])
        }
    }
    
    private func handleQuickAction() {
        guard let quickAction = quickActionProvider.quickAction else {
            return
        }
        
        timeClockManager.handle(quickAction)
        quickActionProvider.quickAction = nil
    }
    
    private func updatePayPeriod() {
        payPeriod = dateProvider.now.getPayPeriod(schedule: payPeriodSchedule, periodEnd: endOfLastPayPeriod)
    }
}
