import Foundation
import Observation

/// Determines which monitor displays the NotchIsland overlay in multi-display setups.
enum DisplaySelectionMode: Equatable, Sendable {
    case followMouse
    case primary
    case named(String)

    var storageValue: String {
        switch self {
        case .followMouse: return "followMouse"
        case .primary: return "primary"
        case let .named(name): return "named:\(name)"
        }
    }

    static func from(storageValue: String?) -> DisplaySelectionMode {
        guard let storageValue else { return .followMouse }
        if storageValue == "primary" { return .primary }
        if storageValue.hasPrefix("named:") {
            return .named(String(storageValue.dropFirst(6)))
        }
        return .followMouse
    }
}

/// Holds top-level UI state for the NotchIsland application.
@MainActor
@Observable
final class AppState {
    // MARK: - Constants

    private enum DefaultsKey {
        static let externalPlacement = "notchisland.display.externalPlacement"
        static let displayMode = "notchisland.display.mode"
        static let compactPillScale = "notchisland.display.compactPillScale"
        static let compactPillHeightScale = "notchisland.display.compactPillHeightScale"
    }

    static let compactPillScaleRange: ClosedRange<Double> = 0.75...1.65
    static let compactPillHeightScaleRange: ClosedRange<Double> = 0.85...1.80

    // MARK: - Properties

    /// Whether the notch panel is currently expanded.
    private(set) var isNotchExpanded = false

    /// Whether the Settings window has been requested to open.
    private(set) var isSettingsRequested = false

    /// Placement of the Floating Pill on notchless / external displays.
    var externalPlacement: ExternalDisplayPlacement {
        didSet {
            userDefaults.set(externalPlacement.rawValue, forKey: DefaultsKey.externalPlacement)
        }
    }

    /// Which monitor hosts the NotchIsland overlay when multiple displays are connected.
    var displayMode: DisplaySelectionMode {
        didSet {
            userDefaults.set(displayMode.storageValue, forKey: DefaultsKey.displayMode)
        }
    }

    /// User-configurable width scale multiplier for the compact pill (`0.75...1.65`).
    var compactPillScale: Double {
        didSet {
            let clamped = Self.clamp(compactPillScale, to: Self.compactPillScaleRange)
            if clamped != compactPillScale {
                compactPillScale = clamped
                return
            }
            userDefaults.set(clamped, forKey: DefaultsKey.compactPillScale)
        }
    }

    /// User-configurable height/thickness scale multiplier for the compact pill (`0.85...1.80`).
    var compactPillHeightScale: Double {
        didSet {
            let clamped = Self.clamp(compactPillHeightScale, to: Self.compactPillHeightScaleRange)
            if clamped != compactPillHeightScale {
                compactPillHeightScale = clamped
                return
            }
            userDefaults.set(clamped, forKey: DefaultsKey.compactPillHeightScale)
        }
    }

    private let userDefaults: UserDefaults

    // MARK: - Lifecycle

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        if let rawPlacement = userDefaults.string(forKey: DefaultsKey.externalPlacement),
           let parsed = ExternalDisplayPlacement(rawValue: rawPlacement) {
            self.externalPlacement = parsed
        } else {
            self.externalPlacement = .belowMenuBar
        }
        self.displayMode = DisplaySelectionMode.from(storageValue: userDefaults.string(forKey: DefaultsKey.displayMode))
        let storedScale = userDefaults.object(forKey: DefaultsKey.compactPillScale) as? Double ?? 1.1
        self.compactPillScale = Self.clamp(storedScale, to: Self.compactPillScaleRange)
        let storedHeightScale = userDefaults.object(forKey: DefaultsKey.compactPillHeightScale) as? Double ?? 1.05
        self.compactPillHeightScale = Self.clamp(storedHeightScale, to: Self.compactPillHeightScaleRange)
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    // MARK: - Public Methods

    /// Toggles the notch between compact and expanded states.
    func toggleNotch() {
        isNotchExpanded.toggle()
        AppLogger.app.debug("Notch toggled: expanded=\(self.isNotchExpanded)")
    }

    /// Expands the notch if it is currently collapsed.
    func expandNotch() {
        guard !isNotchExpanded else { return }
        isNotchExpanded = true
    }

    /// Collapses the notch if it is currently expanded.
    func collapseNotch() {
        guard isNotchExpanded else { return }
        isNotchExpanded = false
    }

    /// Marks that the user requested opening Settings.
    func requestSettings() {
        isSettingsRequested = true
    }

    /// Resets the pending Settings request flag after handling.
    func consumeSettingsRequest() {
        isSettingsRequested = false
    }
}
