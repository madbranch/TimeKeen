import SwiftData
import SwiftUI
import WidgetKit

private struct Provider: TimelineProvider {
    let modelContainer: ModelContainer

    func placeholder(in context: Context) -> WeeklyWidgetEntry {
        .example
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (WeeklyWidgetEntry) -> Void) {
        completion(context.isPreview ? .example : timeline().entries[0])
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<WeeklyWidgetEntry>) -> Void) {
        completion(timeline())
    }

    private func timeline() -> Timeline<WeeklyWidgetEntry> {
        let now = Date.now
        do {
            let entries = try WeeklyWidgetEntry.timeline(at: now, container: modelContainer,
                                                         defaults: SharedData.userDefaults)
            return Timeline(entries: entries, policy: .atEnd)
        } catch {
            let unavailable = WeeklyWidgetEntry(date: now, progress: nil, sessionStart: nil)
            return Timeline(entries: [unavailable], policy: .after(now + 15 * 60))
        }
    }
}

private extension WeeklyWidgetEntry {
    static var example: Self {
        let now = Date.now
        let start = Calendar.current.dateInterval(of: .weekOfYear, for: now)!.start
        let entry = TimeEntry(from: start, to: start + 24.5 * 3600)
        let progress = WeeklyProgress(containing: now, entries: [entry], targetMinutes: WeeklyTarget.defaultMinutes)
        return Self(date: now, progress: progress, sessionStart: nil)
    }
}

private struct WeeklyWidgetView: View {
    let entry: WeeklyWidgetEntry

    var body: some View {
        if let progress = entry.progress {
            VStack(alignment: .leading, spacing: 4) {
                Text("This week")
                    .font(.subheadline.weight(.semibold))
                Group {
                    if let start = entry.weekTimerStart {
                        Text(.currentDate, format: .timer(countingUpIn: start..<progress.week.end))
                    } else {
                        Text(progress.worked.clockText)
                    }
                }
                .font(.system(.largeTitle, design: .rounded, weight: .bold))

                Spacer(minLength: 0)
                Group {
                    if let start = entry.weekTimerStart {
                        ProgressView(timerInterval: start...(start + progress.target), countsDown: false) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                    } else {
                        ProgressView(value: min(progress.worked, progress.target), total: progress.target)
                    }
                }
                .progressViewStyle(.linear)
                .tint(ColorPalette.secondary.color)
                .accessibilityHidden(true)

                Text("Target · \(progress.target.clockText)")
                    .font(.caption)
                Spacer(minLength: 0)
                footer(progress)
                    .font(.subheadline.weight(.semibold))
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            Text(TimeClockActionError.unavailable.localizedDescription)
        }
    }

    @ViewBuilder
    private func footer(_ progress: WeeklyProgress) -> some View {
        if let start = entry.sessionStart {
            HStack(spacing: 5) {
                Image(systemName: "play.fill")
                    .imageScale(.small)
                    .accessibilityLabel("Clocked in")
                if start <= entry.date {
                    Text(start, style: .timer)
                } else {
                    Text(TimeInterval.zero.clockText)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(progress.balanceText)
        }
    }
}

struct TimeKeenWidgetExtension: Widget {
    private let modelContainer = DataModel.createModelContainer()

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WeeklyWidgetEntry.kind, provider: Provider(modelContainer: modelContainer)) { entry in
            WeeklyWidgetView(entry: entry)
                .containerBackground(ColorPalette.primary.color.gradient, for: .widget)
                .foregroundStyle(.white)
        }
        .configurationDisplayName("This week")
        .description("Track your hours against your weekly target.")
        .supportedFamilies([.systemSmall])
    }
}

#Preview(as: .systemSmall) {
    TimeKeenWidgetExtension()
} timeline: {
    WeeklyWidgetEntry.example
}
