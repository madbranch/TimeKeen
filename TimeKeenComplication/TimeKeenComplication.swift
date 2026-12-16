import SwiftUI
import WidgetKit

private struct ClockEntry: TimelineEntry {
    let date = Date.now
    let isWorking: Bool?
}

private struct ClockProvider: TimelineProvider {
    func placeholder(in context: Context) -> ClockEntry {
        ClockEntry(isWorking: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (ClockEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClockEntry>) -> Void) {
        // The Watch app requests a reload when the paired clock changes state.
        completion(Timeline(entries: [currentEntry()], policy: .never))
    }

    private func currentEntry() -> ClockEntry {
        ClockEntry(isWorking: WatchClockMirror(userDefaults: SharedData.userDefaults).status?.isWorking)
    }
}

// Match AppIcon.icon/Assets/Helmet.svg in its 1024-point coordinates so the complication
// can render it at the size of the slot without loading an app-sized image.
private struct TimeKeenMark: Shape {
    func path(in rect: CGRect) -> Path {
        let hub = CGPoint(x: 396, y: 652)
        var helmet = Path()
        helmet.addArc(center: CGPoint(x: 512, y: 536), radius: 344,
                      startAngle: .degrees(180), endAngle: .degrees(352), clockwise: false)
        helmet.addQuadCurve(to: CGPoint(x: 864, y: 504.57), control: CGPoint(x: 854.2, y: 499))
        helmet.addArc(center: CGPoint(x: 928, y: 560), radius: 16,
                      startAngle: .degrees(-60), endAngle: .degrees(90), clockwise: false)
        helmet.addArc(center: CGPoint(x: 656, y: 608), radius: 32,
                      startAngle: .degrees(-90), endAngle: .degrees(-180), clockwise: true)
        helmet.addArc(center: hub, radius: 228,
                      startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        helmet.closeSubpath()

        var hands = Path()
        hands.move(to: CGPoint(x: 266.29, y: 565.33))
        hands.addLine(to: hub)
        hands.addLine(to: CGPoint(x: 562.88, y: 485.12))
        let dial = hands.strokedPath(StrokeStyle(lineWidth: 64, lineCap: .round, lineJoin: .round))
            .union(Path(ellipseIn: CGRect(x: hub.x - 64, y: hub.y - 64, width: 128, height: 128)))

        let scale = min(rect.width, rect.height) / 1024
        return helmet.subtracting(dial)
            .applying(CGAffineTransform(translationX: rect.midX - 512 * scale, y: rect.midY - 512 * scale)
                .scaledBy(x: scale, y: scale))
    }
}

private struct ClockIcon: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: ClockEntry

    private var isWorking: Bool { entry.isWorking == true }
    private var label: LocalizedStringKey {
        switch entry.isWorking {
        case true: "Time Keen, clocked in"
        case false: "Time Keen, clocked out"
        case nil: "Time Keen"
        }
    }

    var body: some View {
        ZStack {
            TimeKeenMark()
                .padding(4)
                .unredacted()
            if isWorking {
                Circle().strokeBorder(lineWidth: 2)
            }
        }
        .foregroundStyle(isWorking && renderingMode == .fullColor ? Color.mint : Color.white)
        .widgetAccentable(isWorking)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .containerBackground(for: .widget) { Color.clear }
    }
}

@main
struct TimeKeenComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchClockMirror.complicationKind, provider: ClockProvider()) { entry in
            ClockIcon(entry: entry)
        }
        .configurationDisplayName("Time Keen")
        .description("Open the clock. A ring means you’re clocked in.")
        .supportedFamilies([.accessoryCircular])
    }
}

#Preview("Clock", as: .accessoryCircular) {
    TimeKeenComplication()
} timeline: {
    ClockEntry(isWorking: false)
    ClockEntry(isWorking: true)
}
