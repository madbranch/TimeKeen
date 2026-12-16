import Foundation
import SwiftUI
import SwiftData

struct PayPeriodDetails: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.modelContext) private var context
    @Environment(\.dateProvider) private var dateProvider
    @Query var timeEntries: [TimeEntry]
    private let payPeriod: ClosedRange<Date>
    private let workWeek: Calendar
    private let alongsideClock: Bool
    @State private var selectedWeek: ClosedRange<Date>?
    @State private var choice: ClockTimeChoice?

    @Environment(TimeClockManager.self) private var clock

    init(for payPeriod: ClosedRange<Date>, workWeek: Calendar, alongsideClock: Bool = false) {
        self.payPeriod = payPeriod
        self.workWeek = workWeek
        self.alongsideClock = alongsideClock
        _timeEntries = Query(filter: TimeEntry.overlapping(payPeriod.timesheetInterval),
                             sort: \TimeEntry.start, order: .reverse)
    }

    var body: some View {
        if alongsideClock {
            timesheet
                .contentMargins(.horizontal, 12, for: .scrollContent)
        } else {
            timesheet
                .navigationTitle(textSize.isAccessibilitySize ? "" : title(for: payPeriod))
                .clockErrorAlert(clock)
        }
    }

    private var timesheet: some View {
        let now = dateProvider.now
        let weeks = TimesheetWeek.ranges(in: payPeriod, calendar: workWeek)
        let range = weeks.first { $0 == selectedWeek } ?? weeks.first { $0.contains(now) } ?? weeks[0]
        let week = TimesheetWeek(range: range, entries: timeEntries, clock: clock.snapshot, now: now, calendar: workWeek)
        return List {
            Section {
                if weeks.count > 1 {
                    Picker("Week", selection: Binding(get: { range }, set: { selectedWeek = $0 })) {
                        ForEach(weeks) { dates in
                            Text(title(for: dates)).tag(dates)
                        }
                    }
                }
                TimesheetSummary(week: week)
            } header: {
                if alongsideClock || textSize.isAccessibilitySize {
                    Text(title(for: payPeriod))
                        .accessibilityIdentifier("InlineTimesheetTitle")
                }
            } footer: {
                if week.hasRoundingDifference {
                    Text("Daily decimal hours are rounded. The total uses the full minutes worked.")
                }
            }

            ForEach(week.sessions) { dayGroup in
                Section {
                    if let runningStart = week.runningStart, workWeek.isDate(runningStart, inSameDayAs: dayGroup.id) {
                        currentRunningRow(start: runningStart)
                    }
                    ForEach(dayGroup.entries) { timeEntry in
                        NavigationLink(value: timeEntry) {
                            TimeEntryRow(timeEntry: timeEntry)
                        }
                        .accessibilityIdentifier("TimeEntryLink")
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            context.delete(dayGroup.entries[index])
                        }
                        clock.saveTimesheetChanges(in: context)
                    }
                } header: {
                    HStack {
                        Text(dayGroup.id.formatted(date: .complete, time: .omitted))
                        Spacer()
                        if let day = week.days.first(where: { $0.id == dayGroup.id }) {
                            Text(Formatting.timeIntervalFormatter.string(from: day.worked) ?? "")
                        }
                    }
                }
            }
        }
        // The running row disappears as soon as its clock-out is saved.
        .sheet(item: $choice) { ClockTimePicker(choice: $0) }
    }

    private func title(for dates: ClosedRange<Date>) -> String {
        let formatter = Formatting.yearlessDateformatter
        return "\(formatter.string(from: dates.lowerBound)) – \(formatter.string(from: dates.upperBound))"
    }

    private func currentRunningRow(start: Date) -> some View {
        Button {
            choice = clock.timeChoice(for: .clockOut, now: dateProvider.now)
        } label: {
            CurrentRunningRow(start: start, duration: clock.clockInDuration)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("CurrentClockedInRow")
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }
}

private struct CurrentRunningRow: View {
    let start: Date
    let duration: TimeInterval

    var body: some View {
        HStack {
            Text("\(Formatting.startEndFormatter.string(from: start)) - Now")
            Spacer()
            Text(Formatting.timeIntervalFormatter.string(from: duration) ?? "")
                .foregroundStyle(.secondary)
            Text("Clock Out")
                .foregroundStyle(.tint)
                .fontWeight(.medium)
        }
    }
}

#Preview {
    let container = Previewing.modelContainer
    for timeEntry in Previewing.someTimeEntries {
        container.mainContext.insert(timeEntry)
    }
    let calendar = Calendar.current
    let from = calendar.date(from: DateComponents(year: 2024, month: 9, day: 5)) ?? Date.now
    let to = calendar.date(from: DateComponents(year: 2024, month: 9, day: 12)) ?? Date.now

    return PayPeriodDetails(for: from...to, workWeek: calendar)
        .modelContainer(container)
        .environment(TimeClockManager(service: TimeClockManager.actionService(context: container.mainContext)))
}
