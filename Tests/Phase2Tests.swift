import CoreAudio
import Foundation
import Testing
@testable import NotchIsland

private final class MockAudioHardwareBackend: AudioHardwareBackend, @unchecked Sendable {
    var devices: [AudioDevice]
    var shouldFailSwitch = false
    var volume: Float? = 0.5
    private(set) var setDefaultCallCount = 0

    init(devices: [AudioDevice]) {
        self.devices = devices
    }

    func fetchOutputDevices() -> [AudioDevice] {
        devices
    }

    func setDefaultOutputDevice(deviceID: AudioDeviceID) -> Bool {
        setDefaultCallCount += 1
        guard !shouldFailSwitch, devices.contains(where: { $0.id == deviceID }) else {
            return false
        }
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

    func getDefaultOutputVolume() -> Float? {
        volume
    }

    func setDefaultOutputVolume(_ volume: Float) -> Bool {
        self.volume = max(0, min(1, volume))
        return true
    }
}

@Suite("Phase 2 — CoreAudio Output Switcher")
struct Phase2Tests {
    // MARK: - Transport & Symbol Mapping

    @Test("AudioTransportType maps CoreAudio constants and resolves SF Symbols")
    func transportAndSymbolMapping() {
        #expect(AudioTransportType.from(coreAudioTransport: kAudioDeviceTransportTypeBuiltIn) == .builtIn)
        #expect(AudioTransportType.from(coreAudioTransport: kAudioDeviceTransportTypeBluetoothLE) == .bluetooth)
        #expect(AudioTransportType.from(coreAudioTransport: kAudioDeviceTransportTypeUSB) == .usb)
        #expect(AudioTransportType.from(coreAudioTransport: kAudioDeviceTransportTypeHDMI) == .displayPort)
        #expect(AudioTransportType.from(coreAudioTransport: kAudioDeviceTransportTypeAirPlay) == .airPlay)
        #expect(AudioTransportType.from(coreAudioTransport: kAudioDeviceTransportTypeVirtual) == .virtual)
        #expect(AudioTransportType.from(coreAudioTransport: 0xFFFF_FFFF) == .unknown)

        let airpods = AudioDevice(id: 1, uid: "ap", name: "Huy's AirPods Pro", transportType: .bluetooth, isDefaultOutput: false)
        let macSpeakers = AudioDevice(id: 2, uid: "mbp", name: "MacBook Pro Speakers", transportType: .builtIn, isDefaultOutput: true)
        let usbDac = AudioDevice(id: 3, uid: "dac", name: "FiiO K7", transportType: .usb, isDefaultOutput: false)
        let monitor = AudioDevice(id: 4, uid: "mon", name: "LG UltraFine", transportType: .displayPort, isDefaultOutput: false)

        #expect(airpods.symbolName == "airpodspro")
        #expect(macSpeakers.symbolName == "laptopcomputer")
        #expect(usbDac.symbolName == "cable.connector")
        #expect(monitor.symbolName == "display")
    }

    // MARK: - AudioDeviceManager Switching & Edge Cases

    @Test("selectDevice switches by UID and handles missing or failing devices safely")
    @MainActor
    func selectDeviceAndErrors() {
        let initial = [
            AudioDevice(id: 10, uid: "uid-mbp", name: "MacBook Pro Speakers", transportType: .builtIn, isDefaultOutput: true),
            AudioDevice(id: 20, uid: "uid-airpods", name: "AirPods Pro", transportType: .bluetooth, isDefaultOutput: false)
        ]
        let backend = MockAudioHardwareBackend(devices: initial)
        let manager = AudioDeviceManager(backend: backend)
        manager.refreshDevices()

        #expect(manager.activeDevice?.uid == "uid-mbp")

        // Selecting already-active device is a fast no-op.
        #expect(manager.selectDevice(uid: "uid-mbp") == true)
        #expect(backend.setDefaultCallCount == 0)

        // Switching to missing UID fails gracefully without crashing.
        #expect(manager.selectDevice(uid: "uid-unknown") == false)
        #expect(manager.lastSwitchError != nil)
        #expect(manager.activeDevice?.uid == "uid-mbp")

        // Switching to valid UID updates activeDevice and clears error.
        #expect(manager.selectDevice(uid: "uid-airpods") == true)
        #expect(manager.activeDevice?.uid == "uid-airpods")
        #expect(manager.lastSwitchError == nil)

        // Backend failure preserves current activeDevice and records error.
        backend.shouldFailSwitch = true
        #expect(manager.selectDevice(uid: "uid-mbp") == false)
        #expect(manager.activeDevice?.uid == "uid-airpods")
        #expect(manager.lastSwitchError != nil)
    }

    @Test("cycleNextOutputDevice wraps around and no-ops on single/empty list")
    @MainActor
    func cycleOutputDevice() {
        let emptyManager = AudioDeviceManager(backend: MockAudioHardwareBackend(devices: []))
        emptyManager.refreshDevices()
        #expect(emptyManager.cycleNextOutputDevice() == false)

        let devices = [
            AudioDevice(id: 1, uid: "a", name: "A", transportType: .builtIn, isDefaultOutput: true),
            AudioDevice(id: 2, uid: "b", name: "B", transportType: .bluetooth, isDefaultOutput: false),
            AudioDevice(id: 3, uid: "c", name: "C", transportType: .usb, isDefaultOutput: false)
        ]
        let manager = AudioDeviceManager(backend: MockAudioHardwareBackend(devices: devices))
        manager.refreshDevices()

        #expect(manager.cycleNextOutputDevice(step: 1) == true)
        #expect(manager.activeDevice?.uid == "b")
        #expect(manager.cycleNextOutputDevice(step: 1) == true)
        #expect(manager.activeDevice?.uid == "c")
        #expect(manager.cycleNextOutputDevice(step: 1) == true)
        #expect(manager.activeDevice?.uid == "a")

        // Backward wrap: a -> c
        #expect(manager.cycleNextOutputDevice(step: -1) == true)
        #expect(manager.activeDevice?.uid == "c")
    }

    @Test("adjustVolume clamps cleanly between 0 and 1")
    @MainActor
    func volumeClamping() {
        let backend = MockAudioHardwareBackend(devices: [])
        backend.volume = 0.9
        let manager = AudioDeviceManager(backend: backend)
        manager.refreshDevices()

        #expect(manager.adjustVolume(delta: 0.5) == true)
        #expect(manager.currentVolume == 1.0)

        #expect(manager.adjustVolume(delta: -1.5) == true)
        #expect(manager.currentVolume == 0.0)

        // External hardware volume change (e.g. keyboard media key) syncs immediately.
        backend.volume = 0.42
        manager.syncVolumeFromHardware()
        #expect(manager.currentVolume == 0.42)
    }

    // MARK: - Live CoreAudio Read-Only Smoke Test

    @Test("CoreAudioHardwareBackend queries local output devices without crashing")
    func coreAudioReadOnlySmoke() {
        let backend = CoreAudioHardwareBackend()
        let devices = backend.fetchOutputDevices()
        for device in devices {
            #expect(!device.uid.isEmpty)
            #expect(!device.name.isEmpty)
        }
    }
}
