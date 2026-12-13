import Combine
import Foundation
import SwiftUI
import SwiftData
import WidgetKit

struct PayPeriodDetails: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dateProvider) private var dateProvider
    @Query var timeEntries: [TimeEntry]
    private let payPeriod: ClosedRange<Date>

    @Environment(TimeClockManager.self) private var clock

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(for payPeriod: ClosedRange<Date>) {
        self.payPeriod = payPeriod
        _timeEntries = Query(filter: TimeEntry.predicate(start: payPeriod.lowerBound, end: payPeriod.upperBound), sort: \TimeEntry.start, order: .reverse)
    }

    var body: some View {
        List {
            // Group entries by day
            // Build grouped days from the query, which is already sorted to show most-recent days first.
            let grouped = timeEntries.filter { payPeriod.contains($0.start) }
                .groupByDay()

            // Determine if the clock-in day already exists in the grouped days
            let runningStart = clock.snapshot.clockInDate.flatMap { payPeriod.contains($0) ? $0 : nil }
            let clockInDayOnly = runningStart.flatMap { Calendar.current.dateOnly(from: $0) }
            let hasClockInDayInGroups = grouped.contains { $0.id == clockInDayOnly }
            
            // If the running clock-in belongs to a day that has no existing entries, show it as its own day section and include duration in its header
            if let runningStart, !hasClockInDayInGroups {
                Section {
                    currentRunningRow(start: runningStart)
                } header: {
                    HStack {
                        Text(runningStart.formatted(date: .complete, time: .omitted))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Formatting.timeIntervalFormatter.string(from: clock.clockInDuration) ?? "")
                    }
                }
            }

            // Iterate groups and inject the running entry into its matching day (and include its duration in the header totals)
            ForEach(grouped) { dayGroup in
                let isClockInDay = dayGroup.id == clockInDayOnly
                let extraForHeader: TimeInterval = isClockInDay ? clock.clockInDuration : .zero

                Section {
                    // If this is the clock-in day and we're currently clocked in, show a running row at the top of the day's section
                    if let runningStart, isClockInDay {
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
                        WidgetCenter.shared.reloadTimelines(ofKind: "TimeKeenWidgetExtension")
                    }
                } header: {
                    DailyTimeEntryListSectionHeader(timeEntries: dayGroup.entries, extraDuration: extraForHeader)
                }
            }
        }
        .navigationTitle("\(Formatting.yearlessDateformatter.string(from: payPeriod.lowerBound)) - \(Formatting.yearlessDateformatter.string(from: payPeriod.upperBound))")
        .onAppear {
            clock.refresh(at: dateProvider.now)
        }
        .onReceive(timer) { _ in
            clock.refresh(at: dateProvider.now)
        }
        .clockErrorAlert(clock)
    }

    private func currentRunningRow(start: Date) -> some View {
        Button {
            clock.handle(.clockOut, at: dateProvider.now)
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

    return PayPeriodDetails(for: from...to)
        .modelContainer(container)
        .environment(TimeClockManager(service: TimeClockManager.actionService(context: container.mainContext)))
}
