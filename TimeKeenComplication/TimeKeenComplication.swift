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

// Draw the app mark in its original 1024-point coordinates so the complication
// can render it at the size of the slot without loading an app-sized image.
private struct TimeKeenMark: Shape {
    func path(in rect: CGRect) -> Path {
        let hub = CGPoint(x: 289.5, y: 624)
        var helmet = Path()
        helmet.addArc(center: CGPoint(x: 462, y: 512), radius: 395,
                      startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        helmet.addLine(to: CGPoint(x: 512, y: 512))
        helmet.addArc(center: hub, radius: 222.5,
                      startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        helmet.closeSubpath()

        var brim = Path()
        brim.move(to: CGPoint(x: 760, y: 400))
        brim.addLine(to: CGPoint(x: 957, y: 512))
        brim.addLine(to: CGPoint(x: 760, y: 512))
        brim.closeSubpath()

        var hands = Path()
        hands.move(to: CGPoint(x: 157, y: 536))
        hands.addLine(to: hub)
        hands.addLine(to: CGPoint(x: 457, y: 456))
        let dial = hands.strokedPath(StrokeStyle(lineWidth: 64, lineCap: .round, lineJoin: .round))
            .union(Path(ellipseIn: CGRect(x: hub.x - 64, y: hub.y - 64, width: 128, height: 128)))

        let scale = min(rect.width, rect.height) / 1024
        return helmet.union(brim).subtracting(dial)
            .applying(CGAffineTransform(translationX: rect.midX - 512 * scale, y: rect.midY - 482 * scale)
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
