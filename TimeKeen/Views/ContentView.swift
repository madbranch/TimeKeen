import SwiftUI
import SwiftData
import WidgetKit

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
    @State private var isEditingSettings = false
    @State private var payPeriod: ClosedRange<Date>?
    
    init(quickActionProvider: QuickActionProvider) {
        self.quickActionProvider = quickActionProvider
    }
    
    var body: some View {
        NavigationStack(path: $path) {
            let workWeek = schedule.workWeek(in: calendar)
            CurrentTimeEntryView(workWeek: workWeek, navigate: {
                payPeriod = schedule.range(containing: dateProvider.now, calendar: calendar)
            }, showSettings: {
                isEditingSettings = true
            })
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
                .sheet(isPresented: $isEditingSettings, onDismiss: { clock.didChange?() }) {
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
            WidgetCenter.shared.reloadTimelines(ofKind: "TimeKeenWidgetExtension")
        }
        .onChange(of: quickActionProvider.quickAction, initial: true) { _, action in
            guard let action else { return }
            quickActionProvider.quickAction = nil
            clock.handle(action, at: dateProvider.now)
        }
        .onAppear {
            UIDatePicker.appearance().minuteInterval = minuteInterval
        }
    }
}
