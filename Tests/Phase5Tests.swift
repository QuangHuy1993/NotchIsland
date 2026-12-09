import Foundation
import Testing
@testable import NotchIsland

@Suite("Phase 5 — Seasonal Theme Engine, Asset Cache & Power Guard")
struct Phase5Tests {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "com.quanghuy.NotchIsland.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    // MARK: - Lazy Loading & RAM Unloading

    @Test("ThemeAssetCache loads active theme PDFs/Lottie lazily and purges previous theme on switch")
    @MainActor
    func lazyLoadingAndPurge() {
        let power = PowerStateObserver(initialLowPowerMode: false)
        let cache = ThemeAssetCache()
        let manager = ThemeManager(
            powerObserver: power,
            assetCache: cache,
            userDefaults: makeIsolatedDefaults()
        )

        // Default theme loads 0 decorative assets into RAM.
        manager.start()
        #expect(manager.activeThemeID == DefaultTheme.themeID)
        #expect(manager.loadedAssetCount == 0)

        // Switching to Noel loads its 4 PDF vectors + 1 Lottie JSON.
        #expect(manager.selectTheme(id: ChristmasTheme.themeID, triggerPreviewBurst: false) == true)
        #expect(manager.loadedAssetCount == 5)
        #expect(manager.leftCompactImage() != nil)
        #expect(manager.rightCompactImage() != nil)
        #expect(manager.bottomLeftExpandedImage() != nil)
        #expect(manager.bottomRightExpandedImage() != nil)
        #expect(manager.expandedLottieAnimation() != nil)

        // Switching to Tết purges Noel assets and loads only Tết assets.
        #expect(manager.selectTheme(id: LunarNewYearTheme.themeID, triggerPreviewBurst: false) == true)
        #expect(cache.loadedThemeID == LunarNewYearTheme.themeID)
        #expect(cache.image(named: "snowman.pdf") == nil)
        #expect(manager.loadedAssetCount == 5)
        #expect(manager.leftCompactImage() != nil)
        #expect(manager.rightCompactImage() != nil)
        #expect(manager.bottomLeftExpandedImage() != nil)
        #expect(manager.bottomRightExpandedImage() != nil)
        #expect(manager.expandedLottieAnimation() != nil)

        // Switching back to Default releases everything from RAM.
        #expect(manager.selectTheme(id: DefaultTheme.themeID, triggerPreviewBurst: false) == true)
        #expect(manager.loadedAssetCount == 0)
    }

    // MARK: - Idle vs Active & Power Guard

    @Test("Effects pause when Idle and freeze completely on sleep, lock, low power, or fullscreen")
    @MainActor
    func powerGuardAndIdleGating() {
        let power = PowerStateObserver(initialLowPowerMode: false)
        let manager = ThemeManager(powerObserver: power, userDefaults: makeIsolatedDefaults())
        _ = manager.selectTheme(id: ChristmasTheme.themeID, triggerPreviewBurst: false)

        // Idle compact state: effects must remain paused.
        #expect(manager.shouldAnimateEffects(isExpanded: false) == false)

        // Hover or Expanded enables effects when power is normal.
        manager.setHovering(true)
        #expect(manager.shouldAnimateEffects(isExpanded: false) == true)
        manager.setHovering(false)
        #expect(manager.shouldAnimateEffects(isExpanded: true) == true)

        // System Sleep (lid closed) freezes effects even while expanded.
        power.setSystemSleeping(true)
        #expect(power.isEffectFrozen == true)
        #expect(manager.shouldAnimateEffects(isExpanded: true) == false)
        power.setSystemSleeping(false)

        // Display Sleep freezes effects.
        power.setDisplaySleeping(true)
        #expect(manager.shouldAnimateEffects(isExpanded: true) == false)
        power.setDisplaySleeping(false)

        // Screen Lock freezes effects.
        power.setScreenLocked(true)
        #expect(manager.shouldAnimateEffects(isExpanded: true) == false)
        power.setScreenLocked(false)

        // Low Power Mode freezes effects and blocks burst.
        power.setLowPowerMode(true)
        manager.triggerBurst(duration: .seconds(2))
        #expect(manager.isBurstActive == false)
        #expect(manager.shouldAnimateEffects(isExpanded: true) == false)
        power.setLowPowerMode(false)

        // Fullscreen app freezes effects.
        power.setFullscreenAppActive(true)
        #expect(manager.shouldAnimateEffects(isExpanded: true) == false)
    }

    // MARK: - Seasonal Schedule & Persistence

    @Test("Recommends Noel and Lunar New Year themes accurately on seasonal dates")
    @MainActor
    func seasonalScheduleMatching() throws {
        let power = PowerStateObserver(initialLowPowerMode: false)
        let manager = ThemeManager(powerObserver: power, userDefaults: makeIsolatedDefaults())
        let calendar = Calendar(identifier: .gregorian)

        let christmasEve = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24)))
        let christmasLunar = LunarCalendarEngine.lunarDate(for: christmasEve)
        #expect(manager.recommendedSeasonalThemeID(date: christmasEve, lunarDate: christmasLunar) == ChristmasTheme.themeID)

        // 17/02/2026 = Mùng 1 Tết Bính Ngọ
        let tetDay = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 17)))
        let tetLunar = LunarCalendarEngine.lunarDate(for: tetDay)
        #expect(manager.recommendedSeasonalThemeID(date: tetDay, lunarDate: tetLunar) == LunarNewYearTheme.themeID)

        // 10/02/2026 = 23 tháng Chạp (wrap-around start)
        let taoQuan = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 10)))
        let taoQuanLunar = LunarCalendarEngine.lunarDate(for: taoQuan)
        #expect(manager.recommendedSeasonalThemeID(date: taoQuan, lunarDate: taoQuanLunar) == LunarNewYearTheme.themeID)

        // Regular summer day
        let summer = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15)))
        let summerLunar = LunarCalendarEngine.lunarDate(for: summer)
        #expect(manager.recommendedSeasonalThemeID(date: summer, lunarDate: summerLunar) == nil)
    }

    @Test("Clamps particle count <= 25 and overflow height <= 100pt and persists selection")
    @MainActor
    func particleLimitsAndPersistence() {
        let config = ThemeParticleConfig(kind: .snow, maxCount: 200, fallSpeed: 1, overflowHeight: 500)
        #expect(config.maxCount == 25)
        #expect(config.fallSpeed == 10)
        #expect(config.overflowHeight == 100)

        let defaults = makeIsolatedDefaults()
        let power = PowerStateObserver(initialLowPowerMode: false)
        let first = ThemeManager(powerObserver: power, userDefaults: defaults)
        #expect(first.selectTheme(id: LunarNewYearTheme.themeID, triggerPreviewBurst: false) == true)

        let restored = ThemeManager(powerObserver: power, userDefaults: defaults)
        #expect(restored.activeThemeID == LunarNewYearTheme.themeID)
    }
}
