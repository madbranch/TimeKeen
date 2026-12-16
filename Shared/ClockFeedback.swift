import SwiftUI

struct ClockCheckmark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    @ScaledMetric private var scaledSize: CGFloat = 18
    private var size: CGFloat { min(24, scaledSize) }

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: size * 0.53))
            path.addLine(to: CGPoint(x: size * 0.36, y: size * 0.89))
            path.addLine(to: CGPoint(x: size, y: size * 0.11))
        }
        .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
        .stroke(style: StrokeStyle(lineWidth: size * 0.17, lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { drawn = true }
        }
    }
}

struct WeeklyProgressBar<Fill: ShapeStyle>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: Double?
    let fraction: Double
    let holding: Bool
    var confirmedClockOut = true
    let fill: Fill

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(fill)
                .frame(width: geometry.size.width * (displayed ?? fraction))
        }
        .background(.quaternary, in: Capsule())
        .accessibilityHidden(true)
        // Keep the old width until the picker clears and the saved total is visible.
        // Timer ticks, corrections and changes from another device update quietly.
        .onChange(of: holding ? nil : fraction, initial: true) { previous, next in
            guard let next else { return }
            let animate = previous == nil && displayed != nil && confirmedClockOut && !reduceMotion
            withAnimation(animate ? .easeOut(duration: 0.38) : nil) { displayed = next }
        }
    }
}
