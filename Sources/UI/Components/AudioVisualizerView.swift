import SwiftUI

/// Fluid harmonic audio spectrum visualizer rendered in a single `Canvas` and auto-paused when idle.
struct AudioVisualizerView: View {
    // MARK: - Properties

    let isPlaying: Bool
    var primaryColor: Color = .white
    var secondaryColor: Color = .cyan
    var barCount: Int = 6

    // MARK: - Body

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { context in
            Canvas { graphicsContext, size in
                let time = context.date.timeIntervalSinceReferenceDate
                let count = max(4, barCount)
                let spacing: CGFloat = 2
                let barWidth = max(2, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
                let centerIndex = Double(count - 1) / 2.0

                let gradient = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [secondaryColor, primaryColor]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )

                for index in 0..<count {
                    // Bell-curve envelope makes center bars taller than outer bars.
                    let distFromCenter = abs(Double(index) - centerIndex) / max(1.0, centerIndex)
                    let envelope = 1.0 - 0.35 * distFromCenter

                    let waveA = sin(time * 5.4 + Double(index) * 0.95)
                    let waveB = cos(time * 3.1 - Double(index) * 1.45)
                    let organic = 0.5 + 0.5 * (0.65 * waveA + 0.35 * waveB)

                    let normalizedHeight: CGFloat = isPlaying
                        ? CGFloat(max(0.22, min(1.0, (0.24 + 0.76 * organic) * envelope)))
                        : CGFloat(0.22 * envelope)

                    let barHeight = max(3, size.height * normalizedHeight)
                    let x = CGFloat(index) * (barWidth + spacing)
                    let y = (size.height - barHeight) / 2
                    let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
                    let path = Path(roundedRect: rect, cornerRadius: barWidth / 2)

                    graphicsContext.fill(path, with: isPlaying ? gradient : .color(primaryColor.opacity(0.45)))
                }
            }
        }
    }
}
