import SwiftData
import SwiftUI

struct TimeEntryDetails: View {
    @Bindable var timeEntry: TimeEntry
    @Environment(\.modelContext) private var context
    @Environment(TimeClockManager.self) private var clock
    @Environment(\.editMode) private var editMode
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SharedData.Keys.minuteInterval.rawValue, store: SharedData.userDefaults) var minuteInterval = 15

    private var isEditing: Bool {
        return editMode?.wrappedValue.isEditing == true
    }
    
    init(for timeEntry: TimeEntry) {
        self.timeEntry = timeEntry
    }
    
    var body: some View {
        let startLabel = String(localized: "timeEntry.start", defaultValue: "Start",
                                comment: "Start time of a recorded session, paired with End.")
        List {
            Section("Entry") {
                LabeledContent("Duration") {
                    Text(Formatting.timeIntervalFormatter.string(from: timeEntry.onTheClock) ?? "")
                }
                if isEditing {
                    LabeledContent(startLabel) {
                        IntervalDatePicker(selection: $timeEntry.start, minuteInterval: minuteInterval, in: ...timeEntry.latestStart, displayedComponents: [.date, .hourAndMinute])
                            .frame(minHeight: 28)
                    }
                    LabeledContent("End") {
                        IntervalDatePicker(selection: $timeEntry.end, minuteInterval: minuteInterval, in: timeEntry.earliestEnd..., displayedComponents: [.date, .hourAndMinute])
                            .frame(minHeight: 28)
                    }
                    TextField("Notes", text: $timeEntry.notes, axis: .vertical)
                        .submitLabel(.done)
                } else {
                    LabeledContent(startLabel) {
                        Text(Formatting.startEndWithDateFormatter.string(from: timeEntry.start))
                    }
                    LabeledContent("End") {
                        Text(Formatting.startEndWithDateFormatter.string(from: timeEntry.end))
                    }
                }
                if !isEditing && !timeEntry.notes.isEmpty {
                    Text(timeEntry.notes)
                }
            }
            if isEditing {
                Button("Delete Time Entry", role: .destructive) {
                    context.delete(timeEntry)
                    clock.saveTimesheetChanges(in: context)
                    dismiss()
                }
            }
        }
        .toolbar {
            EditButton()
        }
        .onChange(of: isEditing) {
            if !isEditing {
                clock.saveTimesheetChanges(in: context)
            }
        }
        .onDisappear {
            if isEditing && timeEntry.modelContext != nil {
                clock.saveTimesheetChanges(in: context)
            }
        }
        .clockErrorAlert(clock)
        .navigationTitle("\(timeEntry.start.formatted(date: .abbreviated, time: .omitted))")
    }
}
