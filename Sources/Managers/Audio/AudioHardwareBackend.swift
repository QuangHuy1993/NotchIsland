import AudioToolbox
import CoreAudio
import Foundation

/// Abstraction over CoreAudio HAL so `AudioDeviceManager` can be unit-tested deterministically.
protocol AudioHardwareBackend: Sendable {
    func fetchOutputDevices() -> [AudioDevice]
    func setDefaultOutputDevice(deviceID: AudioDeviceID) -> Bool
    func getDefaultOutputVolume() -> Float?
    func setDefaultOutputVolume(_ volume: Float) -> Bool
}

/// Production CoreAudio HAL backend communicating directly with `kAudioObjectSystemObject`.
final class CoreAudioHardwareBackend: AudioHardwareBackend {
    // MARK: - Public Methods

    func fetchOutputDevices() -> [AudioDevice] {
        let deviceIDs = fetchAllDeviceIDs()
        let defaultOutputID = fetchDefaultOutputDeviceID()

        return deviceIDs.compactMap { deviceID in
            guard hasOutputChannels(deviceID: deviceID),
                  let name = fetchStringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceNameCFString),
                  let uid = fetchStringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceUID)
            else {
                return nil
            }

            let rawTransport = fetchUInt32Property(deviceID: deviceID, selector: kAudioDevicePropertyTransportType) ?? 0
            return AudioDevice(
                id: deviceID,
                uid: uid,
                name: name,
                transportType: AudioTransportType.from(coreAudioTransport: rawTransport),
                isDefaultOutput: deviceID == defaultOutputID
            )
        }
    }

    func setDefaultOutputDevice(deviceID: AudioDeviceID) -> Bool {
        var mutableID = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let systemObject = AudioObjectID(kAudioObjectSystemObject)

        var outputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let statusOutput = AudioObjectSetPropertyData(systemObject, &outputAddress, 0, nil, size, &mutableID)

        var systemSoundAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let statusSystem = AudioObjectSetPropertyData(systemObject, &systemSoundAddress, 0, nil, size, &mutableID)

        return statusOutput == noErr && statusSystem == noErr
    }

    func getDefaultOutputVolume() -> Float? {
        guard let deviceID = fetchDefaultOutputDeviceID() else { return nil }
        if isDeviceMuted(deviceID: deviceID) {
            return 0
        }
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume)
        return status == noErr ? Float(volume) : nil
    }

    private func isDeviceMuted(deviceID: AudioDeviceID) -> Bool {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
        return status == noErr && muted != 0
    }

    func setDefaultOutputVolume(_ volume: Float) -> Bool {
        guard let deviceID = fetchDefaultOutputDeviceID() else { return false }
        var clamped = Float32(max(0, min(1, volume)))
        let size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &clamped)
        return status == noErr
    }

    /// Returns `true` when the active output device is currently streaming audio from any app.
    func isDefaultOutputAudioRunning() -> Bool {
        guard let deviceID = fetchDefaultOutputDeviceID() else { return false }
        var isRunning: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &isRunning)
        return status == noErr && isRunning != 0
    }

    // MARK: - Private CoreAudio Helpers

    private func fetchAllDeviceIDs() -> [AudioDeviceID] {
        var size: UInt32 = 0
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr, size > 0 else {
            return []
        }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.stride
        var devices = [AudioDeviceID](repeating: 0, count: count)
        let status = AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &devices)
        return status == noErr ? devices : []
    }

    private func fetchDefaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : nil
    }

    private func hasOutputChannels(deviceID: AudioDeviceID) -> Bool {
        var size: UInt32 = 0
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<AudioBufferList>.size)
        else {
            return false
        }

        let rawPtr = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPtr.deallocate() }

        let bufferList = rawPtr.assumingMemoryBound(to: AudioBufferList.self)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, bufferList) == noErr else {
            return false
        }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        return buffers.contains { $0.mNumberChannels > 0 }
    }

    private func fetchStringProperty(deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var unmanagedString: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &unmanagedString)
        guard status == noErr, let cfStr = unmanagedString?.takeRetainedValue() else {
            return nil
        }
        return cfStr as String
    }

    private func fetchUInt32Property(deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> UInt32? {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }
}
