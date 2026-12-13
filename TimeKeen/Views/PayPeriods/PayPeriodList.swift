import SwiftUI
import SwiftData
import StoreKit

struct PayPeriodList: View {
    let schedule: TimesheetSchedule
    @Environment(\.calendar) private var calendar
    @Environment(\.dateProvider) private var dateProvider
    @Query(sort: \TimeEntry.start, order: .reverse) var allTimeEntries: [TimeEntry]
    @State private var isPresentingShareSheet = false
    
    var body: some View {
        List(allTimeEntries.group(by: schedule, calendar: calendar)) { payPeriod in
            NavigationLink(value: payPeriod) {
                PayPeriodRow(payPeriod: payPeriod)
            }
            .accessibilityIdentifier("PayPeriodLink")
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Export", systemImage: "square.and.arrow.up") {
                    isPresentingShareSheet = true
                }
            }
            
        }
        .overlay {
            if allTimeEntries.isEmpty {
                ContentUnavailableView {
                    Label("No Time Entries", systemImage: "clock")
                } description: {
                    Text("Time you log will appear here.")
                }
            }
        }
        .sheet(isPresented: $isPresentingShareSheet) {
            timeEntrySharingSheet
        }
        .navigationTitle("Timesheets")
    }
    
    var timeEntrySharingSheet: some View {
        NavigationStack {
            TimeEntrySharingView(timeEntries: allTimeEntries, defaultRange: schedule.range(containing: allTimeEntries.first?.start ?? dateProvider.now, calendar: calendar))
                .navigationTitle("Export")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            isPresentingShareSheet = false
                        }
                    }
                }
                .scrollContentBackground(.hidden)
        }
        .presentationDetents([.medium])
    }
}
