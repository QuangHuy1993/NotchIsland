import Foundation
import ServiceManagement
import Testing
@testable import NotchIsland

private final class MockLaunchAtLoginBackend: LaunchAtLoginBackend, @unchecked Sendable {
    var status: SMAppService.Status = .notRegistered
    var shouldThrow = false

    func register() throws {
        if shouldThrow {
            throw NSError(domain: "NotchIslandTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Register failed"])
        }
        status = .enabled
    }

    func unregister() throws {
        if shouldThrow {
            throw NSError(domain: "NotchIslandTests", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unregister failed"])
        }
        status = .notRegistered
    }
}

@Suite("Phase 7 — Launch at Login & Permission Helper")
struct Phase7Tests {
    @Test("LaunchAtLoginManager toggles SMAppService state and handles errors gracefully")
    @MainActor
    func launchAtLoginLifecycle() {
        let backend = MockLaunchAtLoginBackend()
        let manager = LaunchAtLoginManager(backend: backend)

        #expect(manager.isEnabled == false)
        #expect(manager.setEnabled(true) == true)
        #expect(manager.isEnabled == true)
        #expect(manager.lastError == nil)

        #expect(manager.setEnabled(false) == true)
        #expect(manager.isEnabled == false)

        backend.shouldThrow = true
        #expect(manager.setEnabled(true) == false)
        #expect(manager.isEnabled == false)
        #expect(manager.lastError != nil)
    }

    @Test("PermissionHelper exposes valid macOS Privacy Settings deep-link URLs")
    @MainActor
    func permissionDeepLinks() {
        #expect(PermissionHelper.accessibilitySettingsURL.scheme == "x-apple.systempreferences")
        #expect(PermissionHelper.calendarSettingsURL.absoluteString.contains("Privacy_Calendars"))
        #expect(PermissionHelper.automationSettingsURL.absoluteString.contains("Privacy_Automation"))
    }
}
