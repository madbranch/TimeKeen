import SwiftUI
import SwiftData

extension TimeInterval {
    var clockText: String {
        Duration.seconds(Int(self / 60) * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

struct TimeSheetOnTheClockView: View {
    @Environment(TimeClockManager.self) private var clock
    @AppStorage(SharedData.Keys.weeklyTargetMinutes.rawValue, store: SharedData.userDefaults)
    private var targetMinutes = WeeklyTarget.defaultMinutes
    @Query private var entries: [TimeEntry]

    private let now: Date
    private let calendar: Calendar
    private let navigate: () -> Void
    private let showSettings: () -> Void

    init(now: Date, calendar: Calendar, navigate: @escaping () -> Void, showSettings: @escaping () -> Void) {
        self.now = now
        self.calendar = calendar
        self.navigate = navigate
        self.showSettings = showSettings
        let week = calendar.dateInterval(of: .weekOfYear, for: now)!
        _entries = Query(filter: TimeEntry.overlapping(week))
    }

    var body: some View {
        let progress = WeeklyProgress(containing: now, entries: entries, targetMinutes: targetMinutes,
                                      clock: clock.snapshot, calendar: calendar)
        TodayTotal(seconds: progress.today)
        Spacer(minLength: 24)
        Button(action: navigate) {
            WeeklySummary(progress: progress)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open the current timesheet")
        .accessibilityIdentifier("OnTheClockViewButton")

        if entries.isEmpty && clock.snapshot.canClockIn && clock.snapshot.lastClockOutID == nil {
            Spacer(minLength: 24)
            VStack(spacing: 4) {
                Text("Clock in to start tracking time.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(action: showSettings) {
                    HStack {
                        Text("Set weekly target")
                        Image(systemName: "chevron.forward").imageScale(.small)
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("SetWeeklyTargetButton")
            }
        }
    }
}

private struct TodayTotal: View {
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 72
    let seconds: TimeInterval

    var body: some View {
        let minutes = Int(seconds / 60)
        VStack(spacing: 4) {
            Text("Today")
                .font(.headline)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(minutes / 60, format: .number)
                Text("h").font(.system(size: size / 2, design: .rounded)).foregroundStyle(.secondary)
                    .padding(.trailing, size / 5)
                Text(minutes % 60, format: .number.precision(.integerLength(2)))
                Text("m").font(.system(size: size / 2, design: .rounded)).foregroundStyle(.secondary)
            }
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.45)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today")
        .accessibilityValue(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
        .accessibilityIdentifier("TodayTotal")
    }
}

private struct WeeklySummary: View {
    let progress: WeeklyProgress

    // Display completed minutes throughout so the balance and total add up.
    private var balance: Text {
        if progress.remaining > 0 {
            let remaining = ceil(progress.remaining / 60) * 60
            return Text("\(remaining.clockText) left")
        } else if progress.overTarget >= 60 {
            return Text("\(progress.overTarget.clockText) over target")
        }
        return Text("Target reached")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("This week")
                    Spacer()
                    totals
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("This week")
                    totals
                }
            }
            GeometryReader { geometry in
                Capsule()
                    .fill(LinearGradient(colors: [ColorPalette.primary.color, ColorPalette.secondary.color],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: geometry.size.width * min(1, progress.worked / progress.target))
            }
            .frame(height: 10)
            .background(.quaternary, in: Capsule())
            .accessibilityHidden(true)
            balance
        }
        .font(.headline)
        .monospacedDigit()
        .padding(20)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24))
    }

    private var totals: some View {
        Text("\(progress.worked.clockText) of \(progress.target.clockText)")
            .font(.body)
            .foregroundStyle(.secondary)
    }
}
