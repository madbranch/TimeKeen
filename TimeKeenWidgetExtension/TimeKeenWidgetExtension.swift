import WidgetKit
import SwiftUI
import SwiftData

struct Provider: TimelineProvider {
    let modelContainer: ModelContainer
    
    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }
    
    func placeholder(in context: Context) -> SimpleEntry {
        return SimpleEntry.placeholderEntry
    }
    
    func getSnapshot(in context: Context, completion: @escaping @Sendable (SimpleEntry) -> Void) {
        completion(SimpleEntry.placeholderEntry)
    }
    
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<SimpleEntry>) -> Void) {
        guard let userDefaults = SharedData.userDefaults else {
            let timeline = Timeline(entries: [SimpleEntry.placeholderEntry], policy: .never)
            completion(timeline)
            return
        }
        
        let now = Date.now
        let snapshot = TimeClockActionService(userDefaults: userDefaults).loadSnapshot(now: now)
        let timerStart = snapshot.clockInState == .clockedInWorking ? now - snapshot.clockInDuration : nil
        let payPeriodSchedule = userDefaults.payPeriodSchedule
        let endOfLastPayPeriod = userDefaults.endOfLastPayPeriod
        let payPeriod = now.getPayPeriod(schedule: payPeriodSchedule, periodEnd: endOfLastPayPeriod)
        
        // We fetch data from SwiftData
        let fetchDescriptor = FetchDescriptor(predicate: #Predicate<TimeEntry> { timeEntry in
            return timeEntry.start >= payPeriod.lowerBound && timeEntry.start <= payPeriod.upperBound
        })
        let modelContext = ModelContext(modelContainer)
        let timeEntries = (try? modelContext.fetch(fetchDescriptor)) ?? []
        let entry = SimpleEntry(date: now, timerStart: timerStart, payPeriod: payPeriod, payPeriodOnTheClock: timeEntries.totalOnTheClock)
        var entries = [entry]
        if let timerStart, timerStart > now {
            var runningEntry = entry
            runningEntry.date = timerStart
            entries.append(runningEntry)
        }
        completion(Timeline(entries: entries, policy: .after(payPeriod.upperBound)))
    }
}

struct SimpleEntry: TimelineEntry {
    var date: Date
    let timerStart: Date?
    let payPeriod: ClosedRange<Date>
    let payPeriodOnTheClock: TimeInterval

    static var placeholderEntry: SimpleEntry {
        SimpleEntry(date: .now, timerStart: nil, payPeriod: Date.now...Date.now, payPeriodOnTheClock: .zero)
    }
}

struct TimeKeenWidgetExtensionEntryView : View {
    var entry: Provider.Entry
    
    init(entry: Provider.Entry) {
        self.entry = entry
    }
    
    @Environment(\.widgetFamily) var family
    
    var body: some View {
        switch family {
        case .accessoryCircular:
            Text("C")
        case .accessoryRectangular:
            Text("Rect")
        case .accessoryInline:
            Text("Inline")
        case .systemSmall:
            if let timerDate = entry.timerStart, timerDate <= entry.date {
                VStack {
                    Text("\(timerDate, style: .timer)")
                        .font(.largeTitle)
                        .fontDesign(.rounded)
                        .minimumScaleFactor(0.005)
                        .lineLimit(1)
                    
                    let payPeriodTimerDate = timerDate - entry.payPeriodOnTheClock
                    
                    Text( "**\(payPeriodTimerDate, style: .timer)**\nsince \(Formatting.yearlessDateformatter.string(from: entry.payPeriod.lowerBound))")
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            } else {
                if (entry.payPeriodOnTheClock <= TimeInterval.zero) {
                    Text("**--**\nsince \(Formatting.yearlessDateformatter.string(from: entry.payPeriod.lowerBound))")
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                } else {
                    Text("**\(Formatting.timeIntervalFormatter.string(from: max(entry.payPeriodOnTheClock, TimeInterval())) ?? "--")**\nsince \(Formatting.yearlessDateformatter.string(from: entry.payPeriod.lowerBound))")
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
        default:
            Text("Unsupported widget family")
        }
    }
}

struct TimeKeenWidgetExtension: Widget {
    let kind: String = "TimeKeenWidgetExtension"
    
    let modelContainer: ModelContainer = DataModel.createModelContainer();
    
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider(modelContainer: modelContainer)) { entry in
            TimeKeenWidgetExtensionEntryView(entry: entry)
                .containerBackground(ColorPalette.primary.color.gradient, for: .widget)
                .foregroundStyle(.white)
                .modelContainer(modelContainer)
        }
#if os(watchOS)
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
#else
        .supportedFamilies([.systemSmall])
#endif
    }
}

#Preview(as: .systemSmall) {
    TimeKeenWidgetExtension()
} timeline: {
    SimpleEntry.placeholderEntry
}
