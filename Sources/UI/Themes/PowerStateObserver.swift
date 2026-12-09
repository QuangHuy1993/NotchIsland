import AppKit
import Foundation
import Observation

/// Monitors macOS sleep, lid-close, screen lock, Low Power Mode, and fullscreen transitions
/// so decorative theme animations freeze immediately whenever power saving or privacy requires it.
@MainActor
@Observable
final class PowerStateObserver {
    // MARK: - Properties

    private(set) var isSystemSleeping = false
    private(set) var isDisplaySleeping = false
    private(set) var isScreenLocked = false
    private(set) var isLowPowerMode: Bool
    private(set) var isFullscreenAppActive = false

    /// `true` whenever any power/privacy condition requires freezing all theme animations.
    var isEffectFrozen: Bool {
        isSystemSleeping || isDisplaySleeping || isScreenLocked || isLowPowerMode || isFullscreenAppActive
    }

    @ObservationIgnored private let observerToken = ObserverToken()

    private final class ObserverToken: @unchecked Sendable {
        var workspaceObservers: [NSObjectProtocol] = []
        var distributedObservers: [NSObjectProtocol] = []
        var processObserver: NSObjectProtocol?
        var fullscreenPollTask: Task<Void, Never>?

        func removeAll() {
            fullscreenPollTask?.cancel()
            fullscreenPollTask = nil
            let wsCenter = NSWorkspace.shared.notificationCenter
            workspaceObservers.forEach { wsCenter.removeObserver($0) }
            workspaceObservers.removeAll()

            let distCenter = DistributedNotificationCenter.default()
            distributedObservers.forEach { distCenter.removeObserver($0) }
            distributedObservers.removeAll()

            if let processObserver {
                NotificationCenter.default.removeObserver(processObserver)
                self.processObserver = nil
            }
        }
    }

    // MARK: - Lifecycle

    init(initialLowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled) {
        self.isLowPowerMode = initialLowPowerMode
    }

    deinit {
        observerToken.removeAll()
    }

    // MARK: - Public Methods

    /// Registers workspace, distributed, and power-state observers.
    func start() {
        registerWorkspaceObservers()
        registerDistributedObservers()
        registerLowPowerObserver()
        refreshLowPowerMode()
        evaluateFullscreenState()
        startFullscreenMonitorLoop()
    }

    /// Removes all system observers cleanly.
    func teardown() {
        observerToken.removeAll()
    }

    func refreshLowPowerMode() {
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    // MARK: - Deterministic State Setters (for testing & direct hooks)

    func setSystemSleeping(_ sleeping: Bool) {
        isSystemSleeping = sleeping
    }

    func setDisplaySleeping(_ sleeping: Bool) {
        isDisplaySleeping = sleeping
    }

    func setScreenLocked(_ locked: Bool) {
        isScreenLocked = locked
    }

    func setLowPowerMode(_ enabled: Bool) {
        isLowPowerMode = enabled
    }

    func setFullscreenAppActive(_ active: Bool) {
        isFullscreenAppActive = active
    }

    // MARK: - Private Observer Setup

    private func registerWorkspaceObservers() {
        guard observerToken.workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter

        let willSleep = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isSystemSleeping = true
                AppLogger.theme.info("System sleeping — theme animations frozen")
            }
        }
        let didWake = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isSystemSleeping = false
                AppLogger.theme.info("System woke — theme animations unfrozen")
            }
        }
        let screenSleep = center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isDisplaySleeping = true
                AppLogger.theme.info("Display asleep/lid closed — theme animations frozen")
            }
        }
        let screenWake = center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isDisplaySleeping = false
            }
        }
        let appActivate = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateFullscreenState()
                try? await Task.sleep(for: .milliseconds(350))
                self?.evaluateFullscreenState()
            }
        }
        let spaceChange = center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateFullscreenState()
                try? await Task.sleep(for: .milliseconds(350))
                self?.evaluateFullscreenState()
            }
        }

        observerToken.workspaceObservers = [willSleep, didWake, screenSleep, screenWake, appActivate, spaceChange]
    }

    private func registerDistributedObservers() {
        guard observerToken.distributedObservers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()

        let lock = center.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isScreenLocked = true }
        }
        let unlock = center.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isScreenLocked = false }
        }
        let saverStart = center.addObserver(forName: NSNotification.Name("com.apple.screensaver.didstart"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isScreenLocked = true }
        }
        let saverStop = center.addObserver(forName: NSNotification.Name("com.apple.screensaver.didstop"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isScreenLocked = false }
        }

        observerToken.distributedObservers = [lock, unlock, saverStart, saverStop]
    }

    private func registerLowPowerObserver() {
        guard observerToken.processObserver == nil else { return }
        observerToken.processObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshLowPowerMode()
            }
        }
    }

    private func startFullscreenMonitorLoop() {
        guard observerToken.fullscreenPollTask == nil else { return }
        observerToken.fullscreenPollTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(650))
                    guard !Task.isCancelled, let self else { return }
                    if !self.isSystemSleeping && !self.isDisplaySleeping && !self.isScreenLocked {
                        self.evaluateFullscreenState()
                    }
                } catch {
                    return
                }
            }
        }
    }

    private func evaluateFullscreenState() {
        let screens = NSScreen.screens
        guard !screens.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else {
            isFullscreenAppActive = false
            return
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let hasFullscreenWindow = windows.contains { info in
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID != selfPID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else {
                return false
            }
            if let frontPID, ownerPID != frontPID {
                return false
            }
            return screens.contains { screen in
                abs(bounds.width - screen.frame.width) <= 2 && abs(bounds.height - screen.frame.height) <= 2
            }
        }
        if isFullscreenAppActive != hasFullscreenWindow {
            isFullscreenAppActive = hasFullscreenWindow
        }
    }
}
