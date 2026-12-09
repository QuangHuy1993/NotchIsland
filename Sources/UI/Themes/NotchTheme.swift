import SwiftUI

/// Date range rule used for optional seasonal auto-activation.
enum ThemeSchedule: Sendable, Equatable {
    case gregorianRange(startMonth: Int, startDay: Int, endMonth: Int, endDay: Int)
    case lunarRange(startMonth: Int, startDay: Int, endMonth: Int, endDay: Int)

    /// Evaluates whether `date` (or `lunarDate`) falls within this seasonal range (supports year wrap-around).
    func matches(date: Date, lunarDate: LunarDate, calendar: Calendar = .current) -> Bool {
        switch self {
        case let .gregorianRange(sm, sd, em, ed):
            let comps = calendar.dateComponents([.month, .day], from: date)
            guard let m = comps.month, let d = comps.day else { return false }
            return Self.isDayInRange(month: m, day: d, startMonth: sm, startDay: sd, endMonth: em, endDay: ed)

        case let .lunarRange(sm, sd, em, ed):
            guard !lunarDate.isLeapMonth else { return false }
            return Self.isDayInRange(
                month: lunarDate.month,
                day: lunarDate.day,
                startMonth: sm,
                startDay: sd,
                endMonth: em,
                endDay: ed
            )
        }
    }

    private static func isDayInRange(
        month: Int,
        day: Int,
        startMonth: Int,
        startDay: Int,
        endMonth: Int,
        endDay: Int
    ) -> Bool {
        let current = month * 100 + day
        let start = startMonth * 100 + startDay
        let end = endMonth * 100 + endDay
        if start <= end {
            return current >= start && current <= end
        }
        // Wraps across year boundary (e.g., Chạp 23/12 -> Giêng 05/01).
        return current >= start || current <= end
    }
}

/// Visual particle style drawn by `ParticleEffectView`.
enum ParticleKind: String, Sendable, Equatable {
    case snow
    case peachAndApricotBlossom
    case goldSparkle
}

/// Particle configuration constrained to <= 25 particles and <= 100pt overflow for battery safety.
struct ThemeParticleConfig: Sendable, Equatable {
    let kind: ParticleKind
    let maxCount: Int
    let fallSpeed: Double
    let overflowHeight: CGFloat

    init(kind: ParticleKind, maxCount: Int = 20, fallSpeed: Double = 36, overflowHeight: CGFloat = 84) {
        self.kind = kind
        self.maxCount = max(1, min(25, maxCount))
        self.fallSpeed = max(10, fallSpeed)
        self.overflowHeight = max(40, min(100, overflowHeight))
    }
}

/// Dynamic color palette applied synchronously across Notch background, border, text, and accents.
struct NotchThemePalette: Sendable, Equatable {
    let accentColor: Color
    let secondaryAccent: Color
    let compactBackground: Color
    let compactGlowColor: Color
    let expandedTopColor: Color
    let expandedBottomColor: Color
    let borderColor: Color
    let cardFillColor: Color
    let primaryTextColor: Color
    let secondaryTextColor: Color
}

/// Protocol defining a decorative seasonal or default Notch theme pack.
protocol NotchTheme: Sendable {
    var id: String { get }
    var displayName: String { get }
    var symbolName: String { get }
    var palette: NotchThemePalette { get }
    var particleConfig: ThemeParticleConfig? { get }
    var autoSchedule: ThemeSchedule? { get }
    /// Vector PDF filename inside `Resources/Themes/<id>/` for left compact ear.
    var leftCompactAsset: String? { get }
    /// Vector PDF filename inside `Resources/Themes/<id>/` for right compact ear.
    var rightCompactAsset: String? { get }
    /// Lottie `.json` filename inside `Resources/Themes/<id>/` for expanded header sticker.
    var expandedLottieAsset: String? { get }
    /// Vector PDF filename for bottom-left corner in expanded mode.
    var bottomLeftExpandedAsset: String? { get }
    /// Vector PDF filename for bottom-right corner in expanded mode.
    var bottomRightExpandedAsset: String? { get }
    /// Subtle festive rim light dots drawn around `NotchShape` when enabled.
    var hasFestiveBorderLights: Bool { get }
}
