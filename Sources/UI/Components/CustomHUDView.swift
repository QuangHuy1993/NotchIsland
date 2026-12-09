import SwiftUI

/// Sleek progress bar HUD displayed inside the Notch when hardware volume/brightness keys are pressed.
struct CustomHUDView: View {
    let item: HUDItem
    var accentColor: Color = .white

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.kind.symbolName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accentColor)
                .frame(width: 16)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                    Capsule()
                        .fill(accentColor)
                        .frame(width: max(0, proxy.size.width * CGFloat(item.kind.normalizedLevel)))
                        .animation(SequoiaAnimations.interactiveSpring, value: item.kind.normalizedLevel)
                }
            }
            .frame(height: 5)

            Text("\(Int((item.kind.normalizedLevel * 100).rounded()))%")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
                .contentTransition(.numericText())
                .frame(width: 32, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}
