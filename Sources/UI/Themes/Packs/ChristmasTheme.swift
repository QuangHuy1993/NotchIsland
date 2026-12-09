import SwiftUI

/// Winter Snow Christmas theme featuring Frost White & Ice Blue gradients, crisp Deep Winter Navy text,
/// Snowman & Snowflake vectors, a twinkling star Lottie animation, and 6-point snowflake crystals.
struct ChristmasTheme: NotchTheme {
    static let themeID = "christmas"

    let id = Self.themeID
    let displayName = "Noel"
    let symbolName = "snowflake"
    let palette = NotchThemePalette(
        accentColor: Color(red: 0.01, green: 0.45, blue: 0.82),       // Deep Ice Sapphire
        secondaryAccent: Color(red: 0.84, green: 0.12, blue: 0.26),   // Festive Berry Red
        compactBackground: Color(red: 0.90, green: 0.96, blue: 1.0),  // Frosted Ice White
        compactGlowColor: Color(red: 0.30, green: 0.68, blue: 0.96).opacity(0.80),
        expandedTopColor: Color(red: 0.95, green: 0.98, blue: 1.0),   // Snow White
        expandedBottomColor: Color(red: 0.78, green: 0.91, blue: 1.0), // Soft Sky Ice Blue
        borderColor: Color(red: 0.45, green: 0.74, blue: 0.96).opacity(0.65),
        cardFillColor: Color(red: 0.05, green: 0.26, blue: 0.48).opacity(0.10),
        primaryTextColor: Color(red: 0.05, green: 0.15, blue: 0.27),  // Deep Winter Navy (high contrast)
        secondaryTextColor: Color(red: 0.16, green: 0.34, blue: 0.50) // Crisp Slate Blue
    )
    let particleConfig: ThemeParticleConfig? = ThemeParticleConfig(
        kind: .snow,
        maxCount: 24,
        fallSpeed: 32,
        overflowHeight: 90
    )
    let autoSchedule: ThemeSchedule? = .gregorianRange(startMonth: 12, startDay: 20, endMonth: 12, endDay: 26)
    let leftCompactAsset: String? = "snowman.pdf"
    let rightCompactAsset: String? = "snowflake_crest.pdf"
    let expandedLottieAsset: String? = "twinkle_star.json"
    let bottomLeftExpandedAsset: String? = "christmas_tree.pdf"
    let bottomRightExpandedAsset: String? = "gift_box.pdf"
    let hasFestiveBorderLights = true
}
