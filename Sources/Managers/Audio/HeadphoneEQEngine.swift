import AVFoundation
import Foundation

/// In-process A/B player: mixed tones generated in RAM, shaped by `AVAudioUnitEQ`.
@MainActor
final class HeadphoneEQEngine {
    private(set) var isRunning = false
    private(set) var isEQAudible = true

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var eqUnit: AVAudioUnitEQ?
    private var abTask: Task<Void, Never>?

    deinit {
        abTask?.cancel()
    }

    /// Starts a looping multi-tone buffer so shelf/peak EQ is audible on the current default output.
    func startAB(profile: HeadphoneProfile) {
        stopAB()
        let audioEngine = AVAudioEngine()
        let playerNode = AVAudioPlayerNode()
        let eq = AVAudioUnitEQ(numberOfBands: max(profile.bands.count, 4))
        apply(profile: profile, to: eq, bypass: false)

        audioEngine.attach(playerNode)
        audioEngine.attach(eq)
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        audioEngine.connect(playerNode, to: eq, format: format)
        audioEngine.connect(eq, to: audioEngine.mainMixerNode, format: format)
        audioEngine.mainMixerNode.outputVolume = 0.35

        guard let buffer = Self.makeToneBuffer(format: format) else {
            AppLogger.audio.error("Headphone EQ A/B failed to allocate tone buffer")
            return
        }

        do {
            try audioEngine.start()
            playerNode.scheduleBuffer(buffer, at: nil, options: [.loops])
            playerNode.play()
            engine = audioEngine
            player = playerNode
            eqUnit = eq
            isRunning = true
            isEQAudible = true
            AppLogger.audio.info("Headphone EQ A/B started")
        } catch {
            AppLogger.audio.error("Headphone EQ A/B engine failed: \(error.localizedDescription)")
            audioEngine.stop()
        }
    }

    /// Flips EQ bypass every 2 seconds without labeling which side is playing.
    func beginBlindToggle(profile: HeadphoneProfile) {
        abTask?.cancel()
        if !isRunning {
            startAB(profile: profile)
        }
        abTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, self.isRunning else { return }
                self.isEQAudible.toggle()
                if let eq = self.eqUnit {
                    self.apply(profile: profile, to: eq, bypass: !self.isEQAudible)
                }
            }
        }
    }

    func applyLiveProfile(_ profile: HeadphoneProfile) {
        guard let eqUnit else { return }
        apply(profile: profile, to: eqUnit, bypass: !isEQAudible)
    }

    /// Stops the in-app engine immediately. Must be safe to call from `willSleep` on the main queue.
    func stopAB() {
        abTask?.cancel()
        abTask = nil
        player?.stop()
        engine?.stop()
        player = nil
        eqUnit = nil
        engine = nil
        isRunning = false
        isEQAudible = true
    }

    // MARK: - Private Helpers

    private func apply(profile: HeadphoneProfile, to eq: AVAudioUnitEQ, bypass: Bool) {
        let clamped = profile.clamped()
        eq.globalGain = bypass ? 0 : clamped.preamp
        for index in eq.bands.indices {
            let band = eq.bands[index]
            if index < clamped.bands.count {
                let source = clamped.bands[index]
                band.filterType = Self.unitFilter(for: source.kind)
                band.frequency = source.frequency
                band.gain = bypass ? 0 : source.gain
                band.bandwidth = source.bandwidth
                band.bypass = bypass
            } else {
                band.bypass = true
            }
        }
    }

    private static func unitFilter(for kind: HeadphoneEQFilterKind) -> AVAudioUnitEQFilterType {
        switch kind {
        case .lowShelf: return .lowShelf
        case .parametric: return .parametric
        case .highShelf: return .highShelf
        }
    }

    /// Mix of bass / mid / presence tones so T3 Pro vs wired presets are easy to A/B.
    private static func makeToneBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * 2)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        buffer.frameLength = frameCount
        let frequencies: [Double] = [80, 250, 440, 1_500, 3_500, 6_000]
        let amplitudes: [Double] = [0.22, 0.16, 0.18, 0.14, 0.10, 0.08]
        let channelCount = Int(format.channelCount)
        for channel in 0..<channelCount {
            guard let data = buffer.floatChannelData?[channel] else { continue }
            for frame in 0..<Int(frameCount) {
                let t = Double(frame) / sampleRate
                var sample = 0.0
                for (frequency, amplitude) in zip(frequencies, amplitudes) {
                    sample += sin(2 * Double.pi * frequency * t) * amplitude
                }
                data[frame] = Float(sample * 0.45)
            }
        }
        return buffer
    }
}
