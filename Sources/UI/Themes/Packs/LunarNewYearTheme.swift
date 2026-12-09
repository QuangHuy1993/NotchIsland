import SwiftUI

/// Vietnamese Lunar New Year (Tết Âm Lịch) theme featuring bright Imperial Red, Golden Apricot & Ivory White tones,
/// Hoa Đào & Hoa Mai vectors, a swaying red Lottie lantern, and falling spring blossom petals.
struct LunarNewYearTheme: NotchTheme {
    static let themeID = "lunar_new_year"

    let id = Self.themeID
    let displayName = "Tết ÂL"
    let symbolName = "sparkles"
    let palette = NotchThemePalette(
        accentColor: Color(red: 1.0, green: 0.82, blue: 0.14),        // Bright Apricot Gold
        secondaryAccent: Color(red: 0.98, green: 0.95, blue: 0.88),   // Warm Ivory White
        compactBackground: Color(red: 0.76, green: 0.08, blue: 0.12), // Festive Vermilion Red
        compactGlowColor: Color(red: 1.0, green: 0.82, blue: 0.22).opacity(0.82),
        expandedTopColor: Color(red: 0.82, green: 0.10, blue: 0.14),  // Vibrant Tết Red
        expandedBottomColor: Color(red: 0.56, green: 0.05, blue: 0.09), // Rich Lacquer Crimson
        borderColor: Color(red: 1.0, green: 0.85, blue: 0.30).opacity(0.72),
        cardFillColor: Color(red: 1.0, green: 0.98, blue: 0.94).opacity(0.16),
        primaryTextColor: Color(red: 1.0, green: 0.98, blue: 0.94),   // Crisp Ivory White
        secondaryTextColor: Color(red: 1.0, green: 0.88, blue: 0.56)  // Soft Gold
    )
    let particleConfig: ThemeParticleConfig? = ThemeParticleConfig(
        kind: .peachAndApricotBlossom,
        maxCount: 24,
        fallSpeed: 30,
        overflowHeight: 90
    )
    // Auto-activate from 23 tháng Chạp (Ông Công Ông Táo) through Mùng 5 Tết.
    let autoSchedule: ThemeSchedule? = .lunarRange(startMonth: 12, startDay: 23, endMonth: 1, endDay: 5)
    let leftCompactAsset: String? = "peach_blossom.pdf"
    let rightCompactAsset: String? = "apricot_blossom.pdf"
    let expandedLottieAsset: String? = "red_lantern.json"
    let bottomLeftExpandedAsset: String? = "lucky_envelope.pdf"
    let bottomRightExpandedAsset: String? = "god_of_wealth.pdf"
    let hasFestiveBorderLights = true
}
