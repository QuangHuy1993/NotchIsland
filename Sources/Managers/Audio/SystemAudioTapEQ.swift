import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation

/// Test seam for the process-tap path so sleep/wake order can be asserted without touching HAL.
@MainActor
protocol SystemAudioTapControlling: AnyObject {
    var isActive: Bool { get }
    var realOutputUID: String? { get }
    var lastError: String? { get }
    @discardableResult
    func start(realOutputUID: String, realDeviceID: AudioDeviceID, profile: HeadphoneProfile) -> Bool
    func updateProfile(_ profile: HeadphoneProfile)
    /// Restore the hardware output UID first, then tear the tap down. Must be synchronous on the caller queue.
    func stopRestoringDefaultOutput(using restorer: (String) -> Bool)
}

/// Captures system audio with a CoreAudio process tap, EQs it, and plays it to the real output device.
///
/// Sleep safety: never leave the tap as the default output. `stopRestoringDefaultOutput` always writes the
/// saved hardware UID back before `AudioHardwareDestroyProcessTap`.
@MainActor
final class SystemAudioTapEQ: SystemAudioTapControlling {
    private(set) var isActive = false
    private(set) var realOutputUID: String?
    private(set) var lastError: String?

    private var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var engine: AVAudioEngine?
    private var eqUnit: AVAudioUnitEQ?

    @discardableResult
    func start(realOutputUID: String, realDeviceID: AudioDeviceID, profile: HeadphoneProfile) -> Bool {
        stopGraphKeepingUID()
        self.realOutputUID = realOutputUID

        guard let tapObject = createProcessTap() else {
            lastError = "Không tạo được Process Tap (macOS 15). EQ cả máy đã tắt; A/B trong app vẫn dùng được."
            AppLogger.audio.error("System EQ tap create failed")
            return false
        }
        tapID = tapObject

        let audioEngine = AVAudioEngine()
        let eq = AVAudioUnitEQ(numberOfBands: max(profile.bands.count, 4))
        Self.apply(profile: profile, to: eq)
        audioEngine.attach(eq)

        do {
            audioEngine.prepare()
            try Self.bindHALDevice(tapObject, to: audioEngine.inputNode)
            try Self.bindHALDevice(realDeviceID, to: audioEngine.outputNode)
            let format = audioEngine.inputNode.outputFormat(forBus: 0)
            audioEngine.connect(audioEngine.inputNode, to: eq, format: format)
            audioEngine.connect(eq, to: audioEngine.mainMixerNode, format: format)
            try audioEngine.start()
        } catch {
            lastError = "EQ cả máy không gắn được graph: \(error.localizedDescription)"
            AppLogger.audio.error("System EQ graph failed: \(error.localizedDescription)")
            destroyTap()
            return false
        }

        engine = audioEngine
        eqUnit = eq
        isActive = true
        lastError = nil
        AppLogger.audio.info("System EQ tap started on UID \(realOutputUID)")
        return true
    }

    func updateProfile(_ profile: HeadphoneProfile) {
        guard let eqUnit else { return }
        Self.apply(profile: profile, to: eqUnit)
    }

    func stopRestoringDefaultOutput(using restorer: (String) -> Bool) {
        // Stop IO first so we are not writing to a device while CoreAudio reconfigures for sleep.
        stopGraphKeepingUID()
        if let uid = realOutputUID {
            _ = restorer(uid)
        }
        destroyTap()
        realOutputUID = nil
        isActive = false
        AppLogger.audio.info("System EQ stopped; hardware output restored before tap destroy")
    }

    // MARK: - Private Helpers

    private func stopGraphKeepingUID() {
        engine?.stop()
        engine = nil
        eqUnit = nil
        isActive = false
    }

    private func createProcessTap() -> AudioObjectID? {
        // Exclude our HAL process object (not the raw UNIX pid) or the tap can feedback.
        let excluded = [audioProcessObjectID(forPID: ProcessInfo.processInfo.processIdentifier)].compactMap { $0 }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: excluded)
        description.name = "NotchIsland Headphone EQ"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        var tapObject = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tapObject)
        guard status == noErr, tapObject != kAudioObjectUnknown else {
            return nil
        }
        return tapObject
    }

    private func audioProcessObjectID(forPID pid: pid_t) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pidValue = pid
        var processObject = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let qualifierSize = UInt32(MemoryLayout<pid_t>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            qualifierSize,
            &pidValue,
            &size,
            &processObject
        )
        guard status == noErr, processObject != kAudioObjectUnknown else {
            return nil
        }
        return processObject
    }

    private func destroyTap() {
        guard tapID != kAudioObjectUnknown else { return }
        let status = AudioHardwareDestroyProcessTap(tapID)
        if status != noErr {
            AppLogger.audio.error("AudioHardwareDestroyProcessTap failed: \(status)")
        }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    private static func bindHALDevice(_ deviceID: AudioDeviceID, to node: AVAudioIONode) throws {
        guard let audioUnit = node.audioUnit else {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(kAudioUnitErr_Uninitialized)
            )
        }
        var mutableID = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &mutableID,
            size
        )
        guard status == noErr else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    private static func apply(profile: HeadphoneProfile, to eq: AVAudioUnitEQ) {
        let clamped = profile.clamped()
        eq.globalGain = clamped.preamp
        for index in eq.bands.indices {
            let band = eq.bands[index]
            if index < clamped.bands.count {
                let source = clamped.bands[index]
                switch source.kind {
                case .lowShelf: band.filterType = .lowShelf
                case .parametric: band.filterType = .parametric
                case .highShelf: band.filterType = .highShelf
                }
                band.frequency = source.frequency
                band.gain = source.gain
                band.bandwidth = source.bandwidth
                band.bypass = false
            } else {
                band.bypass = true
            }
        }
    }
}
