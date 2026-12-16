import Combine
import SwiftUI
import SwiftData

enum PayPeriodListValue {
    case payPeriodList
}

extension ClosedRange: @retroactive Identifiable where Bound == Date  {
    public var id: Self { self }
}

struct ContentView: View {
    var quickActionProvider: QuickActionProvider
    @State private var path: NavigationPath = .init()
    @AppStorage(SharedData.Keys.minuteInterval.rawValue, store: SharedData.userDefaults) var minuteInterval = 15
    @State private var schedule = (SharedData.userDefaults ?? .standard).timesheetSchedule
    @Environment(TimeClockManager.self) private var clock
    @Environment(\.dateProvider) private var dateProvider
    @Environment(\.calendar) private var calendar
    @State private var quickChoice: ClockTimeChoice?
    @State private var showingClockOutConfirmation = false
    @State private var isEditingSettings = false
    @State private var payPeriod: ClosedRange<Date>?
    @State private var now = Date.now
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    init(quickActionProvider: QuickActionProvider) {
        self.quickActionProvider = quickActionProvider
    }
    
    var body: some View {
        NavigationStack(path: $path) {
            let workWeek = schedule.workWeek(in: calendar)
            clockScreen(workWeek: workWeek)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Settings", systemImage: "gear") {
                            isEditingSettings = true
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink(value: PayPeriodListValue.payPeriodList, label: {
                            Label("Timesheets", systemImage: "list.bullet.rectangle")
                        })
                        .accessibilityIdentifier("TimeSheetsButton")
                    }
                }
                .navigationDestination(for: PayPeriodListValue.self) { _ in
                    PayPeriodList(schedule: schedule)
                }
                .navigationDestination(for: PayPeriod.self) { payPeriod in
                    PayPeriodDetails(for: payPeriod.range, workWeek: workWeek)
                }
                .navigationDestination(for: TimeEntry.self) { timeEntry in
                    TimeEntryDetails(for: timeEntry)
                }
                .sheet(isPresented: $isEditingSettings, onDismiss: clock.timesheetDidChange) {
                    PayPeriodSettingsSheet(schedule: $schedule)
                }
                .sheet(item: $payPeriod) { payPeriod in
                    NavigationStack {
                        PayPeriodDetails(for: payPeriod, workWeek: workWeek)
                            .navigationDestination(for: TimeEntry.self) { timeEntry in
                                TimeEntryDetails(for: timeEntry)
                            }
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") {
                                        self.payPeriod = nil
                                    }
                                    .accessibilityIdentifier("CurrentTimeSheetDoneButton")
                                }
                            }
                    }
                }
        }
        .onChange(of: schedule) { _, updated in
            (SharedData.userDefaults ?? .standard).timesheetSchedule = updated
        }
        .onChange(of: quickActionProvider.quickAction, initial: true) { _, action in
            guard let action else { return }
            quickActionProvider.quickAction = nil
            quickChoice = clock.timeChoice(for: action, now: dateProvider.now)
        }
        .sheet(item: $quickChoice) { choice in
            ClockTimePicker(choice: choice)
        }
        .environment(\.showingClockOutConfirmation, $showingClockOutConfirmation)
        .onAppear {
            UIDatePicker.appearance().minuteInterval = minuteInterval
            refresh()
        }
        .onReceive(timer) { _ in refresh() }
    }

    private func refresh() {
        now = dateProvider.now
        clock.refresh(at: now)
    }

    private func clockScreen(workWeek: Calendar) -> some View {
        GeometryReader { geometry in
            // Keep the clock and its presented editor in place across width changes.
            // Reserve at least 300 points for the clock and 340 for the timesheet.
            let width = geometry.size.width
            let showsTimesheet = width >= 640
            HStack(spacing: 0) {
                CurrentTimeEntryView(now: now, workWeek: workWeek, navigate: {
                    payPeriod = schedule.range(containing: dateProvider.now, calendar: calendar)
                }, showSettings: {
                    isEditingSettings = true
                })
                .frame(width: showsTimesheet ? max(300, width * 0.45) : width)

                if showsTimesheet {
                    Divider()
                    PayPeriodDetails(for: schedule.range(containing: now, calendar: calendar),
                                     workWeek: workWeek, alongsideClock: true)
                }
            }
        }
    }
}
