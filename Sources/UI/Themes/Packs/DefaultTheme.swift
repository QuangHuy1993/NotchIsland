import SwiftUI

/// Clean macOS Sequoia frosted-glass midnight theme with Apple Sky Blue accents.
struct DefaultTheme: NotchTheme {
    static let themeID = "default"

    let id = Self.themeID
    let displayName = "Sequoia"
    let symbolName = "macbook"
    let palette = NotchThemePalette(
        accentColor: Color(red: 0.25, green: 0.64, blue: 1.0),        // Apple Sequoia Blue
        secondaryAccent: Color(red: 0.36, green: 0.86, blue: 0.96),   // Frosted Cyan
        compactBackground: Color(red: 0.08, green: 0.10, blue: 0.14), // Deep Slate Pill
        compactGlowColor: Color.white.opacity(0.22),
        expandedTopColor: Color(red: 0.09, green: 0.12, blue: 0.17).opacity(0.92),
        expandedBottomColor: Color(red: 0.13, green: 0.17, blue: 0.24).opacity(0.94),
        borderColor: Color.white.opacity(0.24),
        cardFillColor: Color.white.opacity(0.09),
        primaryTextColor: .white,
        secondaryTextColor: Color(red: 0.78, green: 0.84, blue: 0.92)
    )
    let particleConfig: ThemeParticleConfig? = nil
    let autoSchedule: ThemeSchedule? = nil
    let leftCompactAsset: String? = nil
    let rightCompactAsset: String? = nil
    let expandedLottieAsset: String? = nil
    let bottomLeftExpandedAsset: String? = nil
    let bottomRightExpandedAsset: String? = nil
    let hasFestiveBorderLights = false
}
