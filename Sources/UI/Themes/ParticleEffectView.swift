import SwiftUI

/// Renders seasonal particles (6-point snowflake crystals or Tết peach/apricot petals) in a single `Canvas`
/// capped at 30fps and automatically paused when Idle or frozen by `PowerStateObserver`.
struct ParticleEffectView: View {
    // MARK: - Particle Seed

    private struct ParticleSeed: Sendable {
        let xFraction: Double
        let phaseOffset: Double
        let speedMultiplier: Double
        let size: CGFloat
        let swayAmplitude: CGFloat
        let isAlternateColor: Bool
    }

    // MARK: - Properties

    let config: ThemeParticleConfig
    let isAnimating: Bool
    private let seeds: [ParticleSeed]

    init(config: ThemeParticleConfig, isAnimating: Bool) {
        self.config = config
        self.isAnimating = isAnimating
        self.seeds = (0..<config.maxCount).map { index in
            let h1 = Double((index * 73 + 19) % 97) / 97.0
            let h2 = Double((index * 41 + 7) % 89) / 89.0
            let h3 = 0.75 + 0.55 * (Double((index * 29 + 11) % 53) / 53.0)
            let size = CGFloat(5.0 + Double((index * 17) % 6))
            let sway = CGFloat(6.0 + Double((index * 23) % 10))
            return ParticleSeed(
                xFraction: 0.05 + 0.90 * h1,
                phaseOffset: h2 * 10.0,
                speedMultiplier: h3,
                size: size,
                swayAmplitude: sway,
                isAlternateColor: index % 2 == 0
            )
        }
    }

    // MARK: - Body

    var body: some View {
        if isAnimating {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isAnimating)) { context in
                Canvas { graphicsContext, size in
                    drawParticles(
                        in: &graphicsContext,
                        size: size,
                        time: context.date.timeIntervalSinceReferenceDate
                    )
                }
            }
            .allowsHitTesting(false)
        } else {
            Color.clear
                .allowsHitTesting(false)
        }
    }

    // MARK: - Canvas Drawing

    private func drawParticles(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        guard size.width > 10, size.height > 10 else { return }

        for seed in seeds {
            let cycleDuration = max(1.5, Double(size.height) / (config.fallSpeed * seed.speedMultiplier))
            let progress = ((time + seed.phaseOffset).truncatingRemainder(dividingBy: cycleDuration)) / cycleDuration
            let y = CGFloat(progress) * size.height
            let sway = sin(time * 2.2 + seed.phaseOffset) * seed.swayAmplitude
            let x = max(8, min(size.width - 8, CGFloat(seed.xFraction) * size.width + sway))

            let edgeFade = min(1.0, progress * 5.0) * min(1.0, (1.0 - progress) * 3.5)
            let alpha = max(0.0, min(0.95, edgeFade))

            switch config.kind {
            case .snow:
                drawSnowflake(in: context, center: CGPoint(x: x, y: y), radius: seed.size * 0.65, angle: time * 0.9 + seed.phaseOffset, alpha: alpha, isWhite: seed.isAlternateColor)

            case .peachAndApricotBlossom:
                let petalColor: Color = seed.isAlternateColor
                    ? Color(red: 1.0, green: 0.62, blue: 0.78) // Hoa Đào hồng phấn
                    : Color(red: 1.0, green: 0.86, blue: 0.22) // Hoa Mai vàng
                var petalContext = context
                petalContext.translateBy(x: x, y: y)
                petalContext.rotate(by: .radians(time * 1.4 + seed.phaseOffset))
                let petalRect = CGRect(
                    x: -seed.size * 0.65,
                    y: -seed.size * 0.4,
                    width: seed.size * 1.3,
                    height: seed.size * 0.8
                )
                petalContext.fill(
                    Path(ellipseIn: petalRect),
                    with: .color(petalColor.opacity(alpha))
                )

            case .goldSparkle:
                let rect = CGRect(x: x - seed.size / 2, y: y - seed.size / 2, width: seed.size, height: seed.size)
                context.fill(
                    Path(ellipseIn: rect),
                    with: .color(Color(red: 1.0, green: 0.86, blue: 0.25).opacity(alpha))
                )
            }
        }
    }

    private func drawSnowflake(
        in context: GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        angle: Double,
        alpha: Double,
        isWhite: Bool
    ) {
        var ctx = context
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: .radians(angle))

        var path = Path()
        for branch in 0..<3 {
            let theta = Double(branch) * (.pi / 3.0)
            let dx = cos(theta) * radius
            let dy = sin(theta) * radius
            path.move(to: CGPoint(x: -dx, y: -dy))
            path.addLine(to: CGPoint(x: dx, y: dy))
        }

        let color: Color = isWhite ? .white : Color(red: 0.68, green: 0.88, blue: 1.0)
        ctx.stroke(path, with: .color(color.opacity(alpha)), lineWidth: 1.2)
    }
}
