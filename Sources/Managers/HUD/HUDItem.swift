import Foundation

/// Visual payload displayed in the custom Notch HUD bar.
enum HUDKind: Sendable, Equatable {
    case volume(level: Float, isMuted: Bool)
    case brightness(level: Float)
    case keyboardBacklight(level: Float)

    var symbolName: String {
        switch self {
        case let .volume(level, isMuted):
            if isMuted || level <= 0.001 {
                return "speaker.slash.fill"
            } else if level < 0.34 {
                return "speaker.wave.1.fill"
            } else if level < 0.67 {
                return "speaker.wave.2.fill"
            }
            return "speaker.wave.3.fill"
        case .brightness:
            return "sun.max.fill"
        case .keyboardBacklight:
            return "light.max"
        }
    }

    var normalizedLevel: Float {
        switch self {
        case let .volume(level, isMuted):
            return isMuted ? 0 : max(0, min(1, level))
        case let .brightness(level), let .keyboardBacklight(level):
            return max(0, min(1, level))
        }
    }

    var label: String {
        switch self {
        case .volume: return "Âm lượng"
        case .brightness: return "Độ sáng"
        case .keyboardBacklight: return "Đèn phím"
        }
    }
}

/// Active HUD state rendered by `CustomHUDView`.
struct HUDItem: Identifiable, Sendable, Equatable {
    let id = UUID()
    let kind: HUDKind
    let timestamp: Date
}
