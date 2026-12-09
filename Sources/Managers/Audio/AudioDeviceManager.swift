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
        var isListening = false

        func removeAll() {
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
}
