import AppKit
import CoreAudio
import Foundation
import Observation

/// Follows the default CoreAudio output, applies headphone EQ, and tears the HAL tap down *before* sleep.
@MainActor
@Observable
final class HeadphoneEQManager {
    // MARK: - Properties

    private(set) var match: HeadphoneEQMatch = .bypassSpeakers
    private(set) var activeProfile: HeadphoneProfile = .wiredJack
    private(set) var isEQActive = false
    private(set) var isSleepSuspended = false
    private(set) var lastError: String?
    private(set) var systemEQFailCount = 0
    private(set) var isABRunning = false

    var isEnabled: Bool {
        didSet {
            store.isEnabled = isEnabled
            if !isEnabled {
                sleepSafeBypass()
            } else if !isSleepSuspended {
                syncToActiveDevice()
            }
        }
    }

    var isSystemEQEnabled: Bool {
        didSet {
            store.isSystemEQEnabled = isSystemEQEnabled
            if !isSystemEQEnabled {
                tearDownSystemTapRestoringOutput()
            } else if !isSleepSuspended {
                syncToActiveDevice()
            }
        }
    }

    let engine: HeadphoneEQEngine
    private let audioManager: AudioDeviceManager
    private let store: HeadphoneEQStore
    private let tap: SystemAudioTapControlling
    private let wakeDelay: Duration
    private let maxSystemFailures: Int

    @ObservationIgnored private let observerToken = ObserverToken()
    @ObservationIgnored private var wakeTask: Task<Void, Never>?

    private final class ObserverToken: @unchecked Sendable {
        var workspaceObservers: [NSObjectProtocol] = []

        func removeAll() {
            let center = NSWorkspace.shared.notificationCenter
            workspaceObservers.forEach { center.removeObserver($0) }
            workspaceObservers.removeAll()
        }
    }

    // MARK: - Lifecycle

    init(
        audioManager: AudioDeviceManager,
        store: HeadphoneEQStore = HeadphoneEQStore(),
        engine: HeadphoneEQEngine = HeadphoneEQEngine(),
        tap: SystemAudioTapControlling = SystemAudioTapEQ(),
        wakeDelay: Duration = .seconds(1),
        maxSystemFailures: Int = 3
    ) {
        self.audioManager = audioManager
        self.store = store
        self.engine = engine
        self.tap = tap
        self.wakeDelay = wakeDelay
        self.maxSystemFailures = maxSystemFailures
        self.isEnabled = store.isEnabled
        self.isSystemEQEnabled = store.isSystemEQEnabled
    }

    deinit {
        wakeTask?.cancel()
        observerToken.removeAll()
    }

    // MARK: - Public Methods

    func start() {
        recoverOrphanedOutputUID()
        audioManager.onDevicesChanged = { [weak self] in
            self?.syncToActiveDevice()
        }
        registerSleepObservers()
        syncToActiveDevice()
    }

    /// Same HAL teardown as sleep. Call before `audioManager.teardown()` on terminate.
    func teardown() {
        wakeTask?.cancel()
        wakeTask = nil
        observerToken.removeAll()
        audioManager.onDevicesChanged = nil
        sleepSafeBypass()
        store.savedRealOutputUID = nil
    }

    /// Stops in-app A/B and the process tap *on the current thread*. No `Task` hop.
    func sleepSafeBypass() {
        engine.stopAB()
        isABRunning = false
        tearDownSystemTapRestoringOutput()
        isEQActive = false
    }

    func restoreAfterWake() {
        isSleepSuspended = false
        systemEQFailCount = 0
        syncToActiveDevice()
    }

    func profileID(for device: AudioDevice) -> String? {
        if let assigned = store.profileID(forDeviceUID: device.uid) {
            return assigned
        }
        return HeadphoneEQMatcher.match(device).suggestedProfileID
    }

    func assignProfile(id: String, to deviceUID: String) {
        store.setProfileID(id, forDeviceUID: deviceUID)
        if let custom = store.customProfile(id: id) {
            activeProfile = custom
        } else if let builtIn = HeadphoneProfile.builtIn(id: id) {
            activeProfile = store.resolvedProfile(id: builtIn.id)
        }
        syncToActiveDevice()
    }

    func updateActiveProfile(_ profile: HeadphoneProfile) {
        let clamped = profile.clamped()
        store.saveCustomProfile(clamped)
        activeProfile = clamped
        engine.applyLiveProfile(clamped)
        if tap.isActive {
            tap.updateProfile(clamped)
        }
    }

    func toggleAB() {
        guard isEnabled, match.shouldApplyEQ else { return }
        if isABRunning {
            engine.stopAB()
            isABRunning = false
            syncToActiveDevice()
            return
        }
        tearDownSystemTapRestoringOutput()
        engine.beginBlindToggle(profile: activeProfile)
        isABRunning = engine.isRunning
        isEQActive = isABRunning
    }

    func syncToActiveDevice() {
        guard isEnabled, !isSleepSuspended else {
            if !isEnabled {
                sleepSafeBypass()
            }
            return
        }

        guard let device = audioManager.activeDevice else {
            match = .bypassSpeakers
            if !isABRunning {
                sleepSafeBypass()
            }
            return
        }

        // Never treat our own tap/aggregate name as a headphone target.
        if device.name.contains("NotchIsland") || device.transportType == .virtual {
            return
        }

        match = HeadphoneEQMatcher.match(device)
        if let assignedID = store.profileID(forDeviceUID: device.uid) {
            activeProfile = store.resolvedProfile(id: assignedID)
            if assignedID == HeadphoneProfile.t3Pro.id {
                match = .t3Pro
            } else if assignedID == HeadphoneProfile.wiredJack.id {
                match = .wiredJack
            }
        } else if let suggested = match.suggestedProfileID {
            activeProfile = store.resolvedProfile(id: suggested)
        }

        guard match.shouldApplyEQ else {
            if !isABRunning {
                engine.stopAB()
                isABRunning = false
                tearDownSystemTapRestoringOutput()
            }
            isEQActive = isABRunning
            lastError = nil
            return
        }

        if isABRunning {
            engine.applyLiveProfile(activeProfile)
            isEQActive = true
            return
        }

        guard isSystemEQEnabled else {
            tearDownSystemTapRestoringOutput()
            isEQActive = false
            lastError = nil
            return
        }

        startSystemEQ(for: device)
    }

    // MARK: - Private Helpers

    private func startSystemEQ(for device: AudioDevice) {
        if tap.isActive, tap.realOutputUID == device.uid {
            tap.updateProfile(activeProfile)
            isEQActive = true
            lastError = nil
            return
        }

        tearDownSystemTapRestoringOutput()
        store.savedRealOutputUID = device.uid
        let started = tap.start(realOutputUID: device.uid, realDeviceID: device.id, profile: activeProfile)
        if started {
            systemEQFailCount = 0
            isEQActive = true
            lastError = nil
        } else {
            systemEQFailCount += 1
            lastError = tap.lastError ?? "EQ cả máy không khởi động được"
            isEQActive = false
            if systemEQFailCount >= maxSystemFailures {
                isSystemEQEnabled = false
                lastError = "EQ cả máy đã tắt sau \(maxSystemFailures) lần lỗi. Dùng A/B trong app; không retry vô hạn."
                AppLogger.audio.error("System EQ disabled after \(self.maxSystemFailures) failures")
            }
        }
    }

    private func tearDownSystemTapRestoringOutput() {
        let savedUID = tap.realOutputUID ?? store.savedRealOutputUID
        let hasLiveTap = tap.isActive || tap.realOutputUID != nil
        if hasLiveTap {
            tap.stopRestoringDefaultOutput { [audioManager] uid in
                audioManager.restoreDefaultOutput(uid: uid)
            }
        } else if let savedUID {
            _ = audioManager.restoreDefaultOutput(uid: savedUID)
        }
        store.savedRealOutputUID = nil
    }

    private func recoverOrphanedOutputUID() {
        guard let uid = store.savedRealOutputUID else { return }
        _ = audioManager.restoreDefaultOutput(uid: uid)
        store.savedRealOutputUID = nil
        AppLogger.audio.info("Recovered default output UID after previous EQ session: \(uid)")
    }

    private func registerSleepObservers() {
        guard observerToken.workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter

        // Inline on the main queue: a Task hop can run after the Mac has already slept,
        // which is the same class of bug as leaving turbo-off bits across wake.
        let willSleep = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.isSleepSuspended = true
                self.sleepSafeBypass()
                AppLogger.audio.info("Sleep: headphone EQ bypassed and HAL tap destroyed")
            }
        }
        let screenSleep = center.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.isSleepSuspended = true
                self.sleepSafeBypass()
            }
        }
        let didWake = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.scheduleWakeRestore()
            }
        }
        let screenWake = center.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.scheduleWakeRestore()
            }
        }

        observerToken.workspaceObservers = [willSleep, screenSleep, didWake, screenWake]
    }

    private func scheduleWakeRestore() {
        wakeTask?.cancel()
        wakeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.wakeDelay)
            guard !Task.isCancelled else { return }
            self.restoreAfterWake()
            AppLogger.audio.info("Wake: headphone EQ restore attempted after delay")
        }
    }
}
