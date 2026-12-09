import AppKit
import ApplicationServices
import Foundation
import Observation

/// Abstraction over Accessibility trust check for deterministic unit testing.
protocol AccessibilityTrustChecking: Sendable {
    func isProcessTrusted() -> Bool
}

/// Production Accessibility check using `AXIsProcessTrusted()`.
struct SystemAccessibilityTrustChecker: AccessibilityTrustChecking {
    func isProcessTrusted() -> Bool {
        AXIsProcessTrusted()
    }
}

/// Intercepts hardware media keys via `CGEventTap` to show a sleek Notch HUD instead of the default macOS bezel.
/// Uses `Unmanaged.passUnretained` strictly inside the C callback to guarantee zero memory leaks.
@MainActor
@Observable
final class MediaKeyTapManager {
    // MARK: - Media Key Constants (IOKit hidsystem/ev_keymap.h)

    enum MediaKeyCode: Int32, Sendable {
        case soundUp = 0
        case soundDown = 1
        case brightnessUp = 2
        case brightnessDown = 3
        case mute = 7
        case illuminationUp = 21
        case illuminationDown = 22
    }

    // MARK: - Properties

    private(set) var activeHUD: HUDItem?
    private(set) var isTapActive = false
    private(set) var isAccessibilityGranted: Bool

    var isEnabled: Bool {
        didSet {
            userDefaults.set(isEnabled, forKey: DefaultsKey.enabled)
            syncTapLifecycle()
        }
    }

    /// Separate toggle for brightness keys to avoid conflicting with BetterDisplay or MonitorControl.
    var interceptBrightnessEnabled: Bool {
        didSet {
            userDefaults.set(interceptBrightnessEnabled, forKey: DefaultsKey.interceptBrightness)
        }
    }

    private let audioManager: AudioDeviceManager
    private let trustChecker: AccessibilityTrustChecking
    private let userDefaults: UserDefaults

    @ObservationIgnored private let tapBox = TapBox()
    @ObservationIgnored private let hideBox = HideTaskBox()

    private enum DefaultsKey {
        static let enabled = "notchisland.hud.enabled"
        static let interceptBrightness = "notchisland.hud.interceptBrightness"
    }

    private final class TapBox: @unchecked Sendable {
        var machPort: CFMachPort?
        var runLoopSource: CFRunLoopSource?

        func invalidate() {
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
                runLoopSource = nil
            }
            if let port = machPort {
                CFMachPortInvalidate(port)
                machPort = nil
            }
        }
    }

    private final class HideTaskBox: @unchecked Sendable {
        var task: Task<Void, Never>?
    }

    // MARK: - Lifecycle

    init(
        audioManager: AudioDeviceManager,
        trustChecker: AccessibilityTrustChecking = SystemAccessibilityTrustChecker(),
        userDefaults: UserDefaults = .standard
    ) {
        self.audioManager = audioManager
        self.trustChecker = trustChecker
        self.userDefaults = userDefaults
        self.isAccessibilityGranted = trustChecker.isProcessTrusted()

        if userDefaults.object(forKey: DefaultsKey.enabled) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = userDefaults.bool(forKey: DefaultsKey.enabled)
        }
        self.interceptBrightnessEnabled = userDefaults.bool(forKey: DefaultsKey.interceptBrightness)
    }

    deinit {
        hideBox.task?.cancel()
        tapBox.invalidate()
    }

    // MARK: - Public Methods

    /// Starts the `CGEventTap` if enabled and Accessibility permission is granted.
    func start() {
        syncTapLifecycle()
    }

    /// Stops the `CGEventTap` and clears any visible HUD.
    func teardown() {
        hideBox.task?.cancel()
        hideBox.task = nil
        tapBox.invalidate()
        isTapActive = false
        activeHUD = nil
    }

    /// Displays a HUD item for 1.6 seconds before automatically hiding.
    func showHUD(kind: HUDKind, now: Date = .now) {
        activeHUD = HUDItem(kind: kind, timestamp: now)
        hideBox.task?.cancel()
        hideBox.task = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(1600))
                guard !Task.isCancelled, let self else { return }
                self.activeHUD = nil
            } catch {
                // Canceled when a newer HUD event arrives.
            }
        }
    }

    /// Processes a key-down media key event and returns `true` if the event should be swallowed.
    @discardableResult
    func handleMediaKey(rawKeyCode: Int32) -> Bool {
        guard isEnabled, let key = MediaKeyCode(rawValue: rawKeyCode) else {
            return false
        }

        switch key {
        case .soundUp:
            _ = audioManager.adjustVolume(delta: 0.0625)
            showHUD(kind: .volume(level: audioManager.currentVolume, isMuted: audioManager.currentVolume <= 0.001))
            return true

        case .soundDown:
            _ = audioManager.adjustVolume(delta: -0.0625)
            showHUD(kind: .volume(level: audioManager.currentVolume, isMuted: audioManager.currentVolume <= 0.001))
            return true

        case .mute:
            let nextMute = audioManager.currentVolume > 0.001
            _ = audioManager.adjustVolume(delta: nextMute ? -1.0 : 0.5)
            showHUD(kind: .volume(level: audioManager.currentVolume, isMuted: nextMute))
            return true

        case .brightnessUp, .brightnessDown:
            guard interceptBrightnessEnabled else { return false }
            let level: Float = key == .brightnessUp ? 0.75 : 0.45
            showHUD(kind: .brightness(level: level))
            return false

        case .illuminationUp, .illuminationDown:
            let level: Float = key == .illuminationUp ? 0.75 : 0.35
            showHUD(kind: .keyboardBacklight(level: level))
            return false
        }
    }

    // MARK: - Private CGEventTap Setup

    private func syncTapLifecycle() {
        isAccessibilityGranted = trustChecker.isProcessTrusted()
        guard isEnabled, isAccessibilityGranted else {
            tapBox.invalidate()
            isTapActive = false
            return
        }
        guard !isTapActive else { return }

        // Listen specifically to NSSystemDefined (rawValue 14) events for media keys.
        let mask = CGEventMask(1 << 14)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventTapCallback,
            userInfo: refcon
        ) else {
            AppLogger.hud.warning("Failed to create CGEventTap (check Accessibility permissions)")
            isTapActive = false
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        tapBox.machPort = port
        tapBox.runLoopSource = source
        isTapActive = true
        AppLogger.hud.info("Custom HUD CGEventTap started")
    }

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let manager = Unmanaged<MediaKeyTapManager>.fromOpaque(refcon).takeUnretainedValue()
            if let port = manager.tapBox.machPort {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard let nsEvent = NSEvent(cgEvent: event),
              nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == 8
        else {
            return Unmanaged.passUnretained(event)
        }

        let data1 = nsEvent.data1
        let keyCode = Int32((data1 & 0xFFFF_0000) >> 16)
        let keyFlags = data1 & 0x0000_FFFF
        let isKeyDown = ((keyFlags & 0xFF00) >> 8) == 0xA
        guard isKeyDown else {
            return Unmanaged.passUnretained(event)
        }

        let manager = Unmanaged<MediaKeyTapManager>.fromOpaque(refcon).takeUnretainedValue()
        let shouldSwallow = MainActor.assumeIsolated {
            manager.handleMediaKey(rawKeyCode: keyCode)
        }
        return shouldSwallow ? nil : Unmanaged.passUnretained(event)
    }
}
