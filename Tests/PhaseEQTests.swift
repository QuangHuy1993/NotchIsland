import CoreAudio
import Foundation
import Testing
@testable import NotchIsland

private final class MockEQAudioBackend: AudioHardwareBackend, @unchecked Sendable {
    var devices: [AudioDevice]
    private(set) var restoredIDs: [AudioDeviceID] = []

    init(devices: [AudioDevice]) {
        self.devices = devices
    }

    func fetchOutputDevices() -> [AudioDevice] { devices }

    func setDefaultOutputDevice(deviceID: AudioDeviceID) -> Bool {
        restoredIDs.append(deviceID)
        devices = devices.map {
            AudioDevice(
                id: $0.id,
                uid: $0.uid,
                name: $0.name,
                transportType: $0.transportType,
                isDefaultOutput: $0.id == deviceID
            )
        }
        return true
    }

    func getDefaultOutputVolume() -> Float? { 0.5 }
    func setDefaultOutputVolume(_ volume: Float) -> Bool { true }
}

@MainActor
private final class MockSystemAudioTap: SystemAudioTapControlling {
    private(set) var events: [String] = []
    private(set) var isActive = false
    private(set) var realOutputUID: String?
    var lastError: String?
    var shouldFail = false

    func start(realOutputUID: String, realDeviceID: AudioDeviceID, profile: HeadphoneProfile) -> Bool {
        if shouldFail {
            lastError = "tap failed"
            events.append("fail")
            return false
        }
        self.realOutputUID = realOutputUID
        isActive = true
        events.append("start:\(realOutputUID)")
        _ = realDeviceID
        _ = profile
        return true
    }

    func updateProfile(_ profile: HeadphoneProfile) {
        events.append("update:\(profile.id)")
    }

    func stopRestoringDefaultOutput(using restorer: (String) -> Bool) {
        if let uid = realOutputUID {
            events.append("restore:\(uid)")
            _ = restorer(uid)
        }
        events.append("destroy")
        isActive = false
        realOutputUID = nil
    }
}

@Suite("Headphone EQ — matching, persistence, sleep-safe teardown")
struct PhaseEQTests {
    private func isolatedDefaults() -> UserDefaults {
        let name = "com.quanghuy.NotchIsland.eq.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func t3ProDevice(defaultOutput: Bool = true) -> AudioDevice {
        AudioDevice(
            id: 21,
            uid: "bt-t3pro",
            name: "UGREEN HiTune T3 Pro",
            transportType: .bluetooth,
            isDefaultOutput: defaultOutput
        )
    }

    private func wiredDevice(defaultOutput: Bool = true) -> AudioDevice {
        AudioDevice(
            id: 22,
            uid: "jack-ext",
            name: "External Headphones",
            transportType: .builtIn,
            isDefaultOutput: defaultOutput
        )
    }

    private func speakers(defaultOutput: Bool = true) -> AudioDevice {
        AudioDevice(
            id: 10,
            uid: "uid-mbp",
            name: "MacBook Pro Speakers",
            transportType: .builtIn,
            isDefaultOutput: defaultOutput
        )
    }

    @Test("Matcher maps T3 Pro, wired jack, and Mac speakers")
    func matcherProfiles() {
        #expect(HeadphoneEQMatcher.match(t3ProDevice()) == .t3Pro)
        #expect(HeadphoneEQMatcher.match(wiredDevice()) == .wiredJack)
        #expect(
            HeadphoneEQMatcher.match(
                AudioDevice(id: 3, uid: "eh", name: "EH494", transportType: .builtIn, isDefaultOutput: true)
            ) == .wiredJack
        )
        #expect(HeadphoneEQMatcher.match(speakers()) == .bypassSpeakers)
        #expect(
            HeadphoneEQMatcher.match(
                AudioDevice(id: 4, uid: "lg", name: "LG UltraFine", transportType: .displayPort, isDefaultOutput: true)
            ) == .bypassSpeakers
        )
        #expect(HeadphoneEQMatcher.match(t3ProDevice()).shouldApplyEQ)
        #expect(!HeadphoneEQMatcher.match(speakers()).shouldApplyEQ)
        #expect(
            HeadphoneEQMatcher.match(
                AudioDevice(id: 5, uid: "ap", name: "Huy's AirPods Pro", transportType: .bluetooth, isDefaultOutput: true)
            ) == .bypassSpeakers
        )
    }

    @Test("Profile clamp keeps preamp non-positive and gains in range")
    func profileClamp() {
        let wild = HeadphoneProfile(
            id: "t3pro",
            displayName: "x",
            preamp: 8,
            bands: [HeadphoneEQBand(id: 0, kind: .lowShelf, frequency: 5, gain: 40, bandwidth: 99)]
        ).clamped()
        #expect(wild.preamp == 0)
        #expect(wild.bands[0].gain == 24)
        #expect(wild.bands[0].frequency == 20)
        #expect(wild.bands[0].bandwidth == 5)
    }

    @Test("Store persists UID map and custom bands")
    @MainActor
    func storePersistence() {
        let defaults = isolatedDefaults()
        let store = HeadphoneEQStore(userDefaults: defaults)
        #expect(store.isEnabled)
        #expect(!store.isSystemEQEnabled)

        store.setProfileID(HeadphoneProfile.t3Pro.id, forDeviceUID: "bt-t3pro")
        #expect(store.profileID(forDeviceUID: "bt-t3pro") == "t3pro")

        var custom = HeadphoneProfile.t3Pro
        custom.preamp = -5
        store.saveCustomProfile(custom)
        #expect(store.resolvedProfile(id: "t3pro").preamp == -5)
    }

    @Test("Sleep bypass restores hardware UID before destroying the tap")
    @MainActor
    func sleepRestoresThenDestroys() {
        let backend = MockEQAudioBackend(devices: [
            speakers(defaultOutput: false),
            t3ProDevice(defaultOutput: true)
        ])
        let audio = AudioDeviceManager(backend: backend)
        audio.refreshDevices()
        let tap = MockSystemAudioTap()
        let store = HeadphoneEQStore(userDefaults: isolatedDefaults())
        let manager = HeadphoneEQManager(
            audioManager: audio,
            store: store,
            tap: tap,
            wakeDelay: .zero,
            maxSystemFailures: 3
        )
        manager.start()
        manager.isSystemEQEnabled = true

        #expect(tap.events.contains("start:bt-t3pro"))
        #expect(tap.isActive)
        #expect(manager.isEQActive)

        manager.sleepSafeBypass()

        let restoreIndex = tap.events.firstIndex(of: "restore:bt-t3pro")
        let destroyIndex = tap.events.firstIndex(of: "destroy")
        #expect(restoreIndex != nil && destroyIndex != nil)
        #expect(restoreIndex! < destroyIndex!)
        #expect(!tap.isActive)
        #expect(backend.restoredIDs.contains(21))
        #expect(!manager.isEQActive)
    }

    @Test("Teardown twice is a no-op")
    @MainActor
    func teardownIdempotent() {
        let audio = AudioDeviceManager(backend: MockEQAudioBackend(devices: [wiredDevice()]))
        audio.refreshDevices()
        let tap = MockSystemAudioTap()
        let manager = HeadphoneEQManager(
            audioManager: audio,
            store: HeadphoneEQStore(userDefaults: isolatedDefaults()),
            tap: tap,
            wakeDelay: .zero
        )
        manager.start()
        manager.isSystemEQEnabled = true
        manager.teardown()
        manager.teardown()
        #expect(tap.events.filter { $0 == "destroy" }.count == 1)
    }

    @Test("Speakers keep EQ bypassed even when system EQ is on")
    @MainActor
    func speakersNeverEQ() {
        let audio = AudioDeviceManager(backend: MockEQAudioBackend(devices: [speakers()]))
        audio.refreshDevices()
        let tap = MockSystemAudioTap()
        let manager = HeadphoneEQManager(
            audioManager: audio,
            store: HeadphoneEQStore(userDefaults: isolatedDefaults()),
            tap: tap,
            wakeDelay: .zero
        )
        manager.start()
        manager.isSystemEQEnabled = true
        #expect(manager.match == .bypassSpeakers)
        #expect(!tap.isActive)
        #expect(!manager.isEQActive)
    }

    @Test("Three system-tap failures disable system EQ without looping")
    @MainActor
    func systemEQStopsAfterThreeFailures() {
        let audio = AudioDeviceManager(backend: MockEQAudioBackend(devices: [t3ProDevice()]))
        audio.refreshDevices()
        let tap = MockSystemAudioTap()
        tap.shouldFail = true
        let manager = HeadphoneEQManager(
            audioManager: audio,
            store: HeadphoneEQStore(userDefaults: isolatedDefaults()),
            tap: tap,
            wakeDelay: .zero,
            maxSystemFailures: 3
        )
        manager.start()
        manager.isSystemEQEnabled = true
        while manager.isSystemEQEnabled && manager.systemEQFailCount < 5 {
            manager.syncToActiveDevice()
        }
        #expect(!manager.isSystemEQEnabled)
        #expect(manager.systemEQFailCount >= 3)
        #expect(tap.events.filter { $0 == "fail" }.count >= 3)
    }

    @Test("restoreDefaultOutput looks up UID not AudioDeviceID")
    @MainActor
    func restoreByUID() {
        let backend = MockEQAudioBackend(devices: [
            speakers(defaultOutput: true),
            t3ProDevice(defaultOutput: false)
        ])
        let audio = AudioDeviceManager(backend: backend)
        audio.refreshDevices()
        #expect(audio.restoreDefaultOutput(uid: "bt-t3pro"))
        #expect(backend.restoredIDs.last == 21)
        #expect(!audio.restoreDefaultOutput(uid: "missing"))
    }
}
