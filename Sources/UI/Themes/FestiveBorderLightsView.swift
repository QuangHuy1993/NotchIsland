import SwiftUI

/// Subtle festive glowing bulbs along the bottom edge of the notch; freezes cleanly when Idle.
struct FestiveBorderLightsView: View {
    let themeID: String
    let isAnimating: Bool

    private var bulbColors: [Color] {
        if themeID == ChristmasTheme.themeID {
            return [
                Color(red: 1.0, green: 0.30, blue: 0.28),
                Color(red: 0.22, green: 0.88, blue: 0.48),
                Color(red: 1.0, green: 0.84, blue: 0.20),
                Color(red: 0.35, green: 0.78, blue: 1.0)
            ]
        }
        return [
            Color(red: 1.0, green: 0.84, blue: 0.16),
            Color(red: 1.0, green: 0.28, blue: 0.26)
        ]
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.8, paused: !isAnimating)) { context in
            let tick = Int(context.date.timeIntervalSinceReferenceDate * 1.25)
            HStack(spacing: 16) {
                ForEach(0..<9, id: \.self) { index in
                    let color = bulbColors[index % bulbColors.count]
                    let isLit = !isAnimating || ((index + tick) % 2 == 0)
                    Circle()
                        .fill(color.opacity(isLit ? 0.92 : 0.32))
                        .frame(width: 4, height: 4)
                        .shadow(color: isLit ? color.opacity(0.8) : .clear, radius: 3)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
