import CoreAudio
import Foundation
import IOKit.pwr_mgt
import Testing
@testable import NotchIsland

private final class MockKeepAwakeBackend: KeepAwakeAssertionBackend, @unchecked Sendable {
    var shouldSucceed = true
    private(set) var createdCount = 0
    private(set) var releasedIDs: [IOPMAssertionID] = []

    func createDisplayAssertion(reason: String) -> IOPMAssertionID? {
        createdCount += 1
        return shouldSucceed ? IOPMAssertionID(100 + createdCount) : nil
    }

    func releaseAssertion(id: IOPMAssertionID) {
        releasedIDs.append(id)
    }
}

@MainActor
private final class MockAlarmPlayer: PomodoroAlarmPlaying {
    var chimeCount = 0
    func playCompletionChime() { chimeCount += 1 }
}

private struct MockTrustChecker: AccessibilityTrustChecking {
    let trusted: Bool
    func isProcessTrusted() -> Bool { trusted }
}

private final class MockHUDAudioBackend: AudioHardwareBackend, @unchecked Sendable {
    var volume: Float = 0.5
    func fetchOutputDevices() -> [AudioDevice] { [] }
    func setDefaultOutputDevice(deviceID: AudioDeviceID) -> Bool { true }
    func getDefaultOutputVolume() -> Float? { volume }
    func setDefaultOutputVolume(_ volume: Float) -> Bool {
        self.volume = max(0, min(1, volume))
        return true
    }
}

@Suite("Phase 6 — File Shelf, Custom HUD, Pomodoro & System Monitor")
struct Phase6Tests {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "com.quanghuy.NotchIsland.phase6.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    // MARK: - FileShelfManager Tests

    @Test("FileShelfManager persists dropped files, skips invalid URLs, and cleans expired items")
    @MainActor
    func fileShelfLifecycleAndCleanup() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("NotchShelfTest-\(UUID().uuidString)", isDirectory: true)
        let shelfDir = tempRoot.appendingPathComponent("Shelf", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let sampleFile = tempRoot.appendingPathComponent("notes.txt")
        try Data("hello notch".utf8).write(to: sampleFile)
        let missingFile = tempRoot.appendingPathComponent("does-not-exist.txt")

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let manager = FileShelfManager(
            storageDirectory: shelfDir,
            retentionInterval: 3600,
            userDefaults: makeIsolatedDefaults()
        )
        manager.start(now: t0)

        let added = manager.addFiles(urls: [sampleFile, missingFile], now: t0)
        #expect(added.count == 1)
        #expect(manager.items.count == 1)
        #expect(fm.fileExists(atPath: manager.fileURL(for: added[0]).path))

        // Reloading from disk preserves non-expired items.
        let reloaded = FileShelfManager(
            storageDirectory: shelfDir,
            retentionInterval: 3600,
            userDefaults: makeIsolatedDefaults()
        )
        reloaded.start(now: t0.addingTimeInterval(1800))
        #expect(reloaded.items.count == 1)

        // Cleanup past retention deletes item and file on disk.
        let cleanedCount = reloaded.cleanupExpiredItems(now: t0.addingTimeInterval(4000))
        #expect(cleanedCount == 1)
        #expect(reloaded.items.isEmpty)
        #expect(!fm.fileExists(atPath: reloaded.fileURL(for: added[0]).path))
    }

    // MARK: - Custom HUD Tests

    @Test("MediaKeyTapManager respects Accessibility trust and brightness toggle")
    @MainActor
    func customHUDMediaKeys() {
        let audioBackend = MockHUDAudioBackend()
        let audioManager = AudioDeviceManager(backend: audioBackend)
        audioManager.refreshDevices()

        let hudManager = MediaKeyTapManager(
            audioManager: audioManager,
            trustChecker: MockTrustChecker(trusted: false),
            userDefaults: makeIsolatedDefaults()
        )
        hudManager.start()
        #expect(hudManager.isAccessibilityGranted == false)
        #expect(hudManager.isTapActive == false)

        // Volume Up updates audio volume and shows volume HUD.
        #expect(hudManager.handleMediaKey(rawKeyCode: MediaKeyTapManager.MediaKeyCode.soundUp.rawValue) == true)
        if case let .volume(level, isMuted) = hudManager.activeHUD?.kind {
            #expect(level > 0.5)
            #expect(isMuted == false)
        } else {
            Issue.record("Expected volume HUD")
        }

        // Brightness interception off by default -> does not override HUD.
        #expect(hudManager.handleMediaKey(rawKeyCode: MediaKeyTapManager.MediaKeyCode.brightnessUp.rawValue) == false)

        hudManager.interceptBrightnessEnabled = true
        _ = hudManager.handleMediaKey(rawKeyCode: MediaKeyTapManager.MediaKeyCode.brightnessUp.rawValue)
        if case .brightness = hudManager.activeHUD?.kind {
            // Expected
        } else {
            Issue.record("Expected brightness HUD when toggle is enabled")
        }
    }

    // MARK: - Pomodoro Sleep-Safe Tests

    @Test("PomodoroManager computes remaining time from targetEndDate across sleep/wake")
    @MainActor
    func pomodoroTargetDateAccuracy() {
        let alarm = MockAlarmPlayer()
        let manager = PomodoroManager(userDefaults: makeIsolatedDefaults(), alarmPlayer: alarm)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        manager.start(minutes: 25, now: t0)
        #expect(manager.state == .running)
        #expect(manager.formattedRemaining(at: t0.addingTimeInterval(10 * 60)) == "15:00")

        // Pause at +10m, resume at +20m (simulates 10m pause/sleep).
        manager.pause(now: t0.addingTimeInterval(10 * 60))
        #expect(manager.state == .paused)
        #expect(manager.remainingSeconds(at: t0.addingTimeInterval(20 * 60)) == 15 * 60)

        manager.resume(now: t0.addingTimeInterval(20 * 60))
        #expect(manager.formattedRemaining(at: t0.addingTimeInterval(30 * 60)) == "05:00")

        // Sync after targetEndDate transitions cleanly to completed and rings chime once.
        manager.sync(now: t0.addingTimeInterval(36 * 60))
        #expect(manager.state == .completed)
        #expect(manager.remainingSeconds(at: t0.addingTimeInterval(36 * 60)) == 0)
        #expect(alarm.chimeCount == 1)
    }

    // MARK: - System Monitor & Bluetooth Battery Tests

    @Test("SystemStatsManager lazy polling and BluetoothBatteryManager smoke test")
    @MainActor
    func monitorAndBluetoothSmoke() {
        let stats = SystemStatsManager(userDefaults: makeIsolatedDefaults())
        #expect(stats.isMonitoringActive == false)

        stats.setMonitoringActive(true)
        #expect(stats.isMonitoringActive == true)
        #expect(stats.snapshot.memoryTotalGB > 0)
        #expect(stats.snapshot.cpuUsagePercent >= 0 && stats.snapshot.cpuUsagePercent <= 100)

        stats.isEnabled = false
        #expect(stats.isMonitoringActive == false)

        let bluetooth = BluetoothBatteryManager(userDefaults: makeIsolatedDefaults())
        bluetooth.refresh()
        for device in bluetooth.devices {
            #expect((0...100).contains(device.batteryPercent))
        }
    }

    @Test("KeepAwakeManager manages power assertion lifecycle and QuickNoteManager persists text")
    @MainActor
    func keepAwakeAndQuickNote() {
        let backend = MockKeepAwakeBackend()
        let keepAwake = KeepAwakeManager(backend: backend)

        #expect(keepAwake.isActive == false)
        keepAwake.toggle()
        #expect(keepAwake.isActive == true)
        #expect(backend.createdCount == 1)

        // Calling enable twice is idempotent.
        keepAwake.enable()
        #expect(backend.createdCount == 1)

        keepAwake.toggle()
        #expect(keepAwake.isActive == false)
        #expect(backend.releasedIDs == [101])

        // Failing assertion leaves isActive false safely.
        backend.shouldSucceed = false
        keepAwake.enable()
        #expect(keepAwake.isActive == false)

        // QuickNote persistence.
        let defaults = makeIsolatedDefaults()
        let noteManager = QuickNoteManager(userDefaults: defaults)
        noteManager.noteText = "Check Vercel deploy at 15:00"

        let reloaded = QuickNoteManager(userDefaults: defaults)
        #expect(reloaded.noteText == "Check Vercel deploy at 15:00")
        reloaded.clear()
        #expect(reloaded.noteText.isEmpty)
    }
}
