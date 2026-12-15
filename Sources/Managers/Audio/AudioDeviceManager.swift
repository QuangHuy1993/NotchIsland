import AudioToolbox
import CoreAudio
import Foundation
import Observation

/// Manages macOS audio output devices, fast switching, and CoreAudio hardware change listeners.
@MainActor
@Observable
final class AudioDeviceManager {
    // MARK: - Properties

    private final class ListenerToken: @unchecked Sendable {
        var devicesBlock: AudioObjectPropertyListenerBlock?
        var defaultDeviceBlock: AudioObjectPropertyListenerBlock?
        var observedVolumeDeviceID: AudioObjectID?
        var volumeBlock: AudioObjectPropertyListenerBlock?
        var muteBlock: AudioObjectPropertyListenerBlock?
        var isListening = false

        func removeVolumeListeners() {
            guard let deviceID = observedVolumeDeviceID else { return }
            if let block = volumeBlock {
                var addr = AudioObjectPropertyAddress(
                    mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                    mScope: kAudioDevicePropertyScopeOutput,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(deviceID, &addr, DispatchQueue.main, block)
                volumeBlock = nil
            }
            if let block = muteBlock {
                var addr = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyMute,
                    mScope: kAudioDevicePropertyScopeOutput,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(deviceID, &addr, DispatchQueue.main, block)
                muteBlock = nil
            }
            observedVolumeDeviceID = nil
        }

        func removeAll() {
            removeVolumeListeners()
            guard isListening else { return }
            let systemObject = AudioObjectID(kAudioObjectSystemObject)

            if let block = devicesBlock {
                var addr = AudioObjectPropertyAddress(
                    mSelector: kAudioHardwarePropertyDevices,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(systemObject, &addr, DispatchQueue.main, block)
                devicesBlock = nil
            }

            if let block = defaultDeviceBlock {
                var addr = AudioObjectPropertyAddress(
                    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(systemObject, &addr, DispatchQueue.main, block)
                defaultDeviceBlock = nil
            }

            isListening = false
        }
    }

    private let backend: AudioHardwareBackend
    private(set) var outputDevices: [AudioDevice] = []
    private(set) var activeDevice: AudioDevice?
    private(set) var currentVolume: Float = 0.5
    private(set) var lastSwitchError: String?

    /// Invoked after a device list / default-output refresh so EQ can follow the jack or Bluetooth UID.
    var onDevicesChanged: (@MainActor () -> Void)?

    @ObservationIgnored private let listenerToken = ListenerToken()

    // MARK: - Lifecycle

    init(backend: AudioHardwareBackend = CoreAudioHardwareBackend()) {
        self.backend = backend
    }

    deinit {
        listenerToken.removeAll()
    }

    // MARK: - Public Methods

    /// Loads current output devices and registers CoreAudio realtime listeners.
    func start() {
        refreshDevices()
        registerCoreAudioListeners()
        registerVolumeListener(for: activeDevice?.id)
    }

    /// Removes CoreAudio listeners cleanly.
    func teardown() {
        listenerToken.removeAll()
    }

    /// Refreshes the list of available output devices and current volume.
    func refreshDevices() {
        let fetched = backend.fetchOutputDevices()
        outputDevices = fetched
        activeDevice = fetched.first(where: { $0.isDefaultOutput })
        syncVolumeFromHardware()
        if listenerToken.isListening {
            registerVolumeListener(for: activeDevice?.id)
        }
        onDevicesChanged?()
    }

    /// Reads the latest hardware output volume so keyboard media keys and Control Center stay synced.
    func syncVolumeFromHardware() {
        if let volume = backend.getDefaultOutputVolume() {
            currentVolume = volume
        }
    }

    /// Switches both default output and system alert output to the device matching `uid`.
    /// - Returns: `true` if CoreAudio accepted the change.
    @discardableResult
    func selectDevice(uid: String) -> Bool {
        guard let target = outputDevices.first(where: { $0.uid == uid }) else {
            lastSwitchError = "Device not found: \(uid)"
            AppLogger.audio.warning("Audio switch failed — device UID not found: \(uid)")
            return false
        }

        if target.isDefaultOutput {
            lastSwitchError = nil
            return true
        }

        let success = backend.setDefaultOutputDevice(deviceID: target.id)
        if success {
            lastSwitchError = nil
            refreshDevices()
            AppLogger.audio.info("Switched audio output to '\(target.name)'")
        } else {
            lastSwitchError = "CoreAudio failed to switch to \(target.name)"
            AppLogger.audio.error("CoreAudio failed to switch output to '\(target.name)'")
        }
        return success
    }

    /// Cycles to the next or previous output device (used by `Option + Scroll`).
    @discardableResult
    func cycleNextOutputDevice(step: Int = 1) -> Bool {
        guard outputDevices.count > 1 else { return false }
        let currentIndex = outputDevices.firstIndex(where: { $0.isDefaultOutput }) ?? 0
        let count = outputDevices.count
        let nextIndex = ((currentIndex + step) % count + count) % count
        return selectDevice(uid: outputDevices[nextIndex].uid)
    }

    /// Restores default + system output to a previously saved hardware UID.
    /// Used by headphone EQ before destroying a CoreAudio tap so sleep/wake cannot inherit a dead aggregate.
    @discardableResult
    func restoreDefaultOutput(uid: String) -> Bool {
        let devices = outputDevices.isEmpty ? backend.fetchOutputDevices() : outputDevices
        guard let target = devices.first(where: { $0.uid == uid }) else {
            AppLogger.audio.warning("Cannot restore output UID '\(uid)' — device not present")
            return false
        }
        let success = backend.setDefaultOutputDevice(deviceID: target.id)
        if success {
            AppLogger.audio.info("Restored default output to '\(target.name)'")
        }
        return success
    }

    /// Adjusts default output volume by `delta`, clamped to `[0, 1]`.
    @discardableResult
    func adjustVolume(delta: Float) -> Bool {
        let nextVolume = max(0, min(1, currentVolume + delta))
        guard backend.setDefaultOutputVolume(nextVolume) else {
            return false
        }
        currentVolume = nextVolume
        return true
    }

    // MARK: - Private Helpers

    private func registerCoreAudioListeners() {
        guard !listenerToken.isListening else { return }
        let systemObject = AudioObjectID(kAudioObjectSystemObject)

        var devicesAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshDevices()
            }
        }
        if AudioObjectAddPropertyListenerBlock(systemObject, &devicesAddress, DispatchQueue.main, devBlock) == noErr {
            listenerToken.devicesBlock = devBlock
        }

        var defaultAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let defBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshDevices()
            }
        }
        if AudioObjectAddPropertyListenerBlock(systemObject, &defaultAddress, DispatchQueue.main, defBlock) == noErr {
            listenerToken.defaultDeviceBlock = defBlock
        }

        listenerToken.isListening = true
        AppLogger.audio.info("CoreAudio hardware listeners registered")
    }

    private func registerVolumeListener(for deviceID: AudioObjectID?) {
        guard listenerToken.observedVolumeDeviceID != deviceID else { return }
        listenerToken.removeVolumeListeners()
        guard let deviceID else { return }

        var volumeAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let volBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.syncVolumeFromHardware()
            }
        }
        if AudioObjectAddPropertyListenerBlock(deviceID, &volumeAddress, DispatchQueue.main, volBlock) == noErr {
            listenerToken.volumeBlock = volBlock
        }

        var muteAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let mBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.syncVolumeFromHardware()
            }
        }
        if AudioObjectAddPropertyListenerBlock(deviceID, &muteAddress, DispatchQueue.main, mBlock) == noErr {
            listenerToken.muteBlock = mBlock
        }

        listenerToken.observedVolumeDeviceID = deviceID
    }
}
