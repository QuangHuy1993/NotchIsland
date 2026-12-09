import AppKit
import SwiftUI

/// Manages the Preferences `NSWindow` for NotchIsland, bringing it forward even in `.accessory` mode.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    // MARK: - Properties

    private var window: NSWindow?
    private let makeRootView: () -> SettingsView

    // MARK: - Lifecycle

    init(makeRootView: @escaping () -> SettingsView) {
        self.makeRootView = makeRootView
        super.init()
    }

    // MARK: - Public Methods

    /// Opens the Settings window or brings the existing one to the front.
    func show() {
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingView(rootView: makeRootView())
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 532, height: 400),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "NotchIsland — Cài đặt"
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = hosting

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        window = win
    }

    func teardown() {
        window?.close()
        window = nil
    }
}
