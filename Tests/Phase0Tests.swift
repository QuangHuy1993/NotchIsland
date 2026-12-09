import AppKit
import Foundation
import Testing
@testable import NotchIsland

@MainActor
private final class MockStatusBarDriver: StatusBarDriver {
    private(set) var installCount = 0
    private(set) var removeCount = 0
    private(set) var installedMenu: NSMenu?

    var isInstalled: Bool { installedMenu != nil }

    func install(menu: NSMenu) {
        installCount += 1
        installedMenu = menu
    }

    func remove() {
        removeCount += 1
        installedMenu = nil
    }
}

@Suite("Phase 0 — Foundation, Info.plist & App Shell")
struct Phase0Tests {
    // MARK: - Info.plist Validation

    @Test("Resources/Info.plist contains required keys and privacy descriptions")
    func infoPlistValidation() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Tests/
            .deletingLastPathComponent() // NotchIsland/
        let plistURL = projectRoot.appendingPathComponent("Resources/Info.plist")

        #expect(FileManager.default.fileExists(atPath: plistURL.path))

        let data = try Data(contentsOf: plistURL)
        let raw = try PropertyListSerialization.propertyList(from: data, format: nil)
        let dict = try #require(raw as? [String: Any])

        #expect(dict["LSUIElement"] as? Bool == true)
        #expect(dict["CFBundleIdentifier"] as? String == "com.quanghuy.NotchIsland")
        #expect(dict["CFBundleExecutable"] as? String == "NotchIsland")
        #expect(dict["CFBundlePackageType"] as? String == "APPL")
        #expect(dict["LSMinimumSystemVersion"] as? String == "15.0")
        #expect(dict["NSHighResolutionCapable"] as? Bool == true)

        let requiredUsageKeys = [
            "NSAppleEventsUsageDescription",
            "NSCalendarsFullAccessUsageDescription",
            "NSCalendarsUsageDescription"
        ]
        for key in requiredUsageKeys {
            let value = dict[key] as? String
            #expect(value != nil, "Missing usage key: \(key)")
            #expect(value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false, "Empty usage key: \(key)")
        }
    }

    // MARK: - AppLogger Validation

    @Test("AppLogger uses consistent subsystem identifier")
    func appLoggerSubsystem() {
        #expect(AppLogger.subsystem == "com.quanghuy.NotchIsland")
        _ = (
            AppLogger.app,
            AppLogger.window,
            AppLogger.media,
            AppLogger.audio,
            AppLogger.calendar,
            AppLogger.theme,
            AppLogger.hud,
            AppLogger.shelf
        )
    }

    // MARK: - AppState Edge Cases

    @Test("AppState transitions and idempotency")
    @MainActor
    func appStateTransitions() {
        let state = AppState()
        #expect(state.isNotchExpanded == false)
        #expect(state.isSettingsRequested == false)

        state.collapseNotch()
        #expect(state.isNotchExpanded == false)

        state.expandNotch()
        state.expandNotch()
        #expect(state.isNotchExpanded == true)

        state.toggleNotch()
        #expect(state.isNotchExpanded == false)
        state.toggleNotch()
        #expect(state.isNotchExpanded == true)

        state.requestSettings()
        #expect(state.isSettingsRequested == true)
        state.consumeSettingsRequest()
        #expect(state.isSettingsRequested == false)
    }

    // MARK: - MenuBarController Lifecycle, Actions & Idempotency

    @Test("MenuBarController handles setup, menu actions, and teardown safely")
    @MainActor
    func menuBarControllerLifecycle() throws {
        let state = AppState()
        let driver = MockStatusBarDriver()
        var quitCalled = false
        let controller = MenuBarController(driver: driver, appState: state, onQuit: { quitCalled = true })

        // Calling sync/teardown before setup must be a safe no-op.
        controller.syncMenuLabels()
        controller.teardown()
        #expect(driver.removeCount == 0)

        // Calling setup twice must be idempotent.
        controller.setup()
        controller.setup()
        #expect(driver.installCount == 1)
        #expect(driver.isInstalled == true)

        let menu = try #require(driver.installedMenu)
        let toggleItem = try #require(menu.items.first { $0.keyEquivalent == "n" })
        let settingsItem = try #require(menu.items.first { $0.keyEquivalent == "," })
        let quitItem = try #require(menu.items.first { $0.keyEquivalent == "q" })

        #expect(toggleItem.title == "Expand Notch")

        // Simulate clicking Toggle Notch.
        _ = toggleItem.target?.perform(toggleItem.action, with: toggleItem)
        #expect(state.isNotchExpanded == true)
        #expect(toggleItem.title == "Collapse Notch")

        // Simulate clicking Settings...
        _ = settingsItem.target?.perform(settingsItem.action, with: settingsItem)
        #expect(state.isSettingsRequested == true)

        // Simulate clicking Quit.
        _ = quitItem.target?.perform(quitItem.action, with: quitItem)
        #expect(quitCalled == true)

        // Calling teardown twice must be safe and idempotent.
        controller.teardown()
        controller.teardown()
        #expect(driver.removeCount == 1)
        #expect(driver.isInstalled == false)
    }
}
