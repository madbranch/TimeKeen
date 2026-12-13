import SwiftUI

struct PayPeriodSettingsView: View {
    @Binding var schedule: TimesheetSchedule
    @Environment(\.calendar) private var calendar
    @Environment(\.dateProvider) private var dateProvider
    @AppStorage(SharedData.Keys.weeklyTargetMinutes.rawValue, store: SharedData.userDefaults)
    private var weeklyTargetMinutes = WeeklyTarget.defaultMinutes
    @AppStorage(SharedData.Keys.minuteInterval.rawValue, store: SharedData.userDefaults)
    private var minuteInterval = 15 {
        didSet { UIDatePicker.appearance().minuteInterval = minuteInterval }
    }

    var body: some View {
        List {
            Section {
                Picker("Timesheet frequency", selection: frequency) {
                    Text("Weekly").tag(PayPeriodSchedule.Weekly)
                    Text("Every two weeks").tag(PayPeriodSchedule.Biweekly)
                    Text("Every four weeks").tag(PayPeriodSchedule.EveryFourWeeks)
                    Text("Twice monthly").tag(PayPeriodSchedule.FirstAndSixteenth)
                    Text("Monthly").tag(PayPeriodSchedule.Monthly)
                }
                switch schedule.frequency {
                case .Biweekly, .EveryFourWeeks:
                    DatePicker("First day of a timesheet", selection: cycleStart, displayedComponents: .date)
                        .datePickerStyle(.compact)
                case .Weekly, .Monthly, .FirstAndSixteenth:
                    Picker("Week starts on", selection: $schedule.firstWeekday) {
                        ForEach(1...7, id: \.self) { day in
                            Text(calendar.standaloneWeekdaySymbols[day - 1]).tag(day)
                        }
                    }
                }
                if schedule.frequency == .Monthly {
                    Picker("Timesheet ends on", selection: $schedule.monthlyEndDay) {
                        Text("Last day").tag(31)
                        ForEach(1...30, id: \.self) { day in
                            Text("Day \(day)").tag(day)
                        }
                    }
                }

                let target = Duration.seconds(weeklyTargetMinutes * 60)
                    .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
                Stepper(value: $weeklyTargetMinutes, in: WeeklyTarget.minuteRange, step: WeeklyTarget.stepMinutes) {
                    LabeledContent("Weekly target", value: target)
                }
                .accessibilityValue(target)
                .accessibilityIdentifier("WeeklyTargetStepper")
            } header: {
                Text("Timesheet")
            } footer: {
                coverage
            }

            Section("Rounding") {
                Picker("Minute interval", selection: $minuteInterval) {
                    Text("1 minute").tag(1)
                    Text("5 minutes").tag(5)
                    Text("10 minutes").tag(10)
                    Text("15 minutes").tag(15)
                }
            }
            Section("Tip Jar") {
                TipStoreView()
            }
        }
    }

    private var frequency: Binding<PayPeriodSchedule> {
        Binding(get: { schedule.frequency }, set: { newValue in
            schedule.frequency = newValue
            if newValue == .Biweekly || newValue == .EveryFourWeeks {
                schedule.cycleStart = schedule.range(containing: dateProvider.now, calendar: calendar).lowerBound
            }
        })
    }

    private var cycleStart: Binding<Date> {
        Binding(get: {
            schedule.cycleStart
        }, set: {
            schedule.setCycleStart($0, calendar: calendar)
        })
    }

    @ViewBuilder
    private var coverage: some View {
        let days = calendar.standaloneWeekdaySymbols
        let first = days[schedule.firstWeekday - 1]
        switch schedule.frequency {
        case .Weekly:
            let last = days[(schedule.firstWeekday + days.count - 2) % days.count]
            Text("Your timesheet covers \(first) through \(last).")
        case .Biweekly, .EveryFourWeeks:
            Text("Choose the first day of any timesheet. Your week starts on \(first).")
        case .Monthly:
            let range = schedule.range(containing: dateProvider.now, calendar: calendar)
            let start = range.lowerBound.formatted(.dateTime.month().day())
            let end = range.upperBound.formatted(.dateTime.month().day())
            Text("This timesheet covers \(start) through \(end).")
        case .FirstAndSixteenth:
            Text("Timesheets cover the 1st through the 15th and the 16th through the end of the month.")
        }
    }
}
