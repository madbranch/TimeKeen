import SwiftUI

struct TimeClockButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title2, design: .rounded, weight: .semibold))
            .imageScale(.small)
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(
                LinearGradient(colors: [ColorPalette.primary.color, Color(red: 0.06, green: 0.40, blue: 0.50)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Capsule()
            )
            .contentShape(.capsule)
            .shadow(color: ColorPalette.primary.color.opacity(0.18), radius: 8, y: 4)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .saturation(isEnabled ? 1 : 0)
    }
}
