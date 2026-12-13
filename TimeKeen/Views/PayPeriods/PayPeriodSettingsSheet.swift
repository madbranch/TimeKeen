import SwiftUI

struct PayPeriodSettingsSheet: View {
    @Binding var schedule: TimesheetSchedule
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            PayPeriodSettingsView(schedule: $schedule)
                .navigationTitle("Settings")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: dismiss.callAsFunction)
                    }
                }
        }
    }
}
