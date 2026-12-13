import SwiftUI

struct TimesheetSummary: View {
    @Environment(\.locale) private var locale
    let week: TimesheetWeek

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Text("Day")
                        .gridColumnAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Duration")
                    Text("Decimal hours")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)

                ForEach(week.days) { day in
                    row(label: Text(day.id, format: .dateTime.weekday().month().day()), worked: day.worked)
                        .foregroundStyle(day.worked > 0 ? .primary : .secondary)
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                row(label: Text("Total"), worked: week.total)
                    .fontWeight(.semibold)
            }

            VStack(alignment: .leading, spacing: 12) {
                ForEach(week.days) { day in
                    stackedRow(label: Text(day.id, format: .dateTime.weekday().month().day()), worked: day.worked)
                }
                Divider()
                stackedRow(label: Text("Total"), worked: week.total)
            }
        }
        .monospacedDigit()
        .padding(.vertical, 6)
    }

    private func decimalHours(_ worked: TimeInterval) -> String {
        (Double(worked.timesheetHundredths) / 100).formatted(.number.precision(.fractionLength(2)).locale(locale))
    }

    private func row(label: Text, worked: TimeInterval) -> some View {
        let minutes = Int(worked / 60)
        return GridRow {
            label
            Text(Duration.seconds(minutes * 60), format: .time(pattern: .hourMinute))
            Text(decimalHours(worked))
        }
        .accessibilityElement(children: .combine)
    }

    private func stackedRow(label: Text, worked: TimeInterval) -> some View {
        VStack(alignment: .leading) {
            label.font(.headline)
            Text(worked.clockText)
                .accessibilityLabel(worked.clockText(width: .wide))
            Text("\(decimalHours(worked)) decimal hours")
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
