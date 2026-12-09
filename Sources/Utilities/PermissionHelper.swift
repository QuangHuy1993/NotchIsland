import AppKit
import ApplicationServices
import EventKit
import Foundation

/// Centralizes macOS Sequoia permission checks and System Settings deep-links.
@MainActor
enum PermissionHelper {
    // MARK: - Deep Link URLs

    static let accessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!
    static let calendarSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
    )!
    static let automationSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
    )!

    // MARK: - Status Checks

    static var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    static var isCalendarGranted: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    // MARK: - Prompts & Settings Links

    /// Triggers the native macOS Accessibility prompt if not yet trusted.
    static func promptAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(accessibilitySettingsURL)
    }

    static func openCalendarSettings() {
        NSWorkspace.shared.open(calendarSettingsURL)
    }

    static func openAutomationSettings() {
        NSWorkspace.shared.open(automationSettingsURL)
    }
}
