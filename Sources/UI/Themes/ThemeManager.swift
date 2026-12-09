import AppKit
import Foundation
import Lottie
import Observation

/// Manages theme selection, lazy asset loading, seasonal auto-suggestion, and burst/power animation gating.
@MainActor
@Observable
final class ThemeManager {
    // MARK: - Constants

    private enum DefaultsKey {
        static let activeThemeID = "notchisland.theme.activeID"
        static let autoSeasonal = "notchisland.theme.autoSeasonal"
    }

    // MARK: - Properties

    let availableThemes: [any NotchTheme]
    let powerObserver: PowerStateObserver
    private let assetCache: ThemeAssetCache
    private let userDefaults: UserDefaults

    private(set) var activeThemeID: String
    private(set) var isHovering: Bool = false
    private(set) var isBurstActive: Bool = false
    var autoSeasonalEnabled: Bool {
        didSet {
            userDefaults.set(autoSeasonalEnabled, forKey: DefaultsKey.autoSeasonal)
        }
    }

    var activeTheme: any NotchTheme {
        availableThemes.first(where: { $0.id == activeThemeID }) ?? availableThemes[0]
    }

    /// Number of assets currently loaded in RAM (used for verification & diagnostics).
    var loadedAssetCount: Int { assetCache.cachedAssetCount }

    @ObservationIgnored private let taskBox = TaskBox()

    private final class TaskBox: @unchecked Sendable {
        var burstTask: Task<Void, Never>?
    }

    // MARK: - Lifecycle

    init(
        themes: [any NotchTheme] = [DefaultTheme(), ChristmasTheme(), LunarNewYearTheme()],
        powerObserver: PowerStateObserver,
        assetCache: ThemeAssetCache = ThemeAssetCache(),
        userDefaults: UserDefaults = .standard
    ) {
        self.availableThemes = themes.isEmpty ? [DefaultTheme()] : themes
        self.powerObserver = powerObserver
        self.assetCache = assetCache
        self.userDefaults = userDefaults

        let savedID = userDefaults.string(forKey: DefaultsKey.activeThemeID)
        let validID = themes.contains(where: { $0.id == savedID }) ? savedID : themes.first?.id
        self.activeThemeID = validID ?? DefaultTheme.themeID
        self.autoSeasonalEnabled = userDefaults.bool(forKey: DefaultsKey.autoSeasonal)
    }

    deinit {
        taskBox.burstTask?.cancel()
    }

    // MARK: - Public Methods

    /// Loads assets for the currently selected theme lazily.
    func start() {
        assetCache.prepareAssets(for: activeTheme)
    }

    /// Cleans up burst tasks and unloads cached theme assets.
    func teardown() {
        taskBox.burstTask?.cancel()
        taskBox.burstTask = nil
        assetCache.unloadAll()
    }

    /// Applies `themeID` with 1-click, purging old theme assets from RAM and triggering a short preview burst.
    @discardableResult
    func selectTheme(id: String, triggerPreviewBurst: Bool = true) -> Bool {
        guard let target = availableThemes.first(where: { $0.id == id }) else {
            return false
        }
        activeThemeID = target.id
        userDefaults.set(target.id, forKey: DefaultsKey.activeThemeID)

        // Purge previous theme assets and lazily load only the selected theme.
        assetCache.prepareAssets(for: target)
        AppLogger.theme.info("Selected theme '\(target.id)' (cached assets=\(self.assetCache.cachedAssetCount))")

        if triggerPreviewBurst && target.particleConfig != nil {
            triggerBurst(duration: .seconds(4))
        } else {
            isBurstActive = false
            taskBox.burstTask?.cancel()
        }
        return true
    }

    /// Updates cursor hover state for animation gating.
    func setHovering(_ hovering: Bool) {
        isHovering = hovering
    }

    /// Activates a short celebratory burst (3–5s) that automatically pauses afterward to save power.
    func triggerBurst(duration: Duration = .seconds(4)) {
        guard !powerObserver.isEffectFrozen else {
            isBurstActive = false
            return
        }
        taskBox.burstTask?.cancel()
        isBurstActive = true
        taskBox.burstTask = Task { [weak self] in
            do {
                try await Task.sleep(for: duration)
                guard !Task.isCancelled, let self else { return }
                self.isBurstActive = false
            } catch {
                // Canceled when a newer burst starts or manager tears down.
            }
        }
    }

    /// Determines whether heavy effects (particles & Lottie) are allowed to run right now.
    /// Always returns `false` when frozen (sleep/lid closed/lock/low power/fullscreen) or completely Idle.
    func shouldAnimateEffects(isExpanded: Bool) -> Bool {
        guard !powerObserver.isEffectFrozen else { return false }
        return isExpanded || isHovering || isBurstActive
    }

    /// Returns a matching seasonal theme ID if today falls in Noel or Tết Âm Lịch.
    func recommendedSeasonalThemeID(date: Date = .now, lunarDate: LunarDate) -> String? {
        for theme in availableThemes {
            if let schedule = theme.autoSchedule, schedule.matches(date: date, lunarDate: lunarDate) {
                return theme.id
            }
        }
        return nil
    }

    /// Switches theme automatically if `autoSeasonalEnabled` is true and a seasonal schedule matches.
    func applyAutoScheduleIfEnabled(date: Date = .now, lunarDate: LunarDate) {
        guard autoSeasonalEnabled else { return }
        let targetID = recommendedSeasonalThemeID(date: date, lunarDate: lunarDate) ?? DefaultTheme.themeID
        if targetID != activeThemeID {
            _ = selectTheme(id: targetID, triggerPreviewBurst: false)
        }
    }

    // MARK: - Asset Accessors

    func leftCompactImage() -> NSImage? {
        assetCache.image(named: activeTheme.leftCompactAsset)
    }

    func rightCompactImage() -> NSImage? {
        assetCache.image(named: activeTheme.rightCompactAsset)
    }

    func expandedLottieAnimation() -> LottieAnimation? {
        assetCache.lottieAnimation(named: activeTheme.expandedLottieAsset)
    }

    func bottomLeftExpandedImage() -> NSImage? {
        assetCache.image(named: activeTheme.bottomLeftExpandedAsset)
    }

    func bottomRightExpandedImage() -> NSImage? {
        assetCache.image(named: activeTheme.bottomRightExpandedAsset)
    }
}
