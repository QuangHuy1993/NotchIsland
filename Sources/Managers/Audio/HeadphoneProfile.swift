import Foundation

/// Filter shape applied to one headphone EQ band.
enum HeadphoneEQFilterKind: String, Codable, Sendable, CaseIterable {
    case lowShelf
    case parametric
    case highShelf
}

/// One parametric / shelf band plus the bandwidth CoreAudio `AVAudioUnitEQ` expects in octaves.
struct HeadphoneEQBand: Codable, Equatable, Sendable, Identifiable {
    var id: Int
    var kind: HeadphoneEQFilterKind
    var frequency: Float
    var gain: Float
    var bandwidth: Float

    /// Clamps frequency, gain, and bandwidth to values `AVAudioUnitEQ` accepts.
    func clamped() -> HeadphoneEQBand {
        HeadphoneEQBand(
            id: id,
            kind: kind,
            frequency: min(max(frequency, 20), 20_000),
            gain: min(max(gain, -24), 24),
            bandwidth: min(max(bandwidth, 0.05), 5)
        )
    }
}

/// Built-in or user-tuned EQ curve identified independently of CoreAudio `AudioDeviceID`.
struct HeadphoneProfile: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var displayName: String
    var preamp: Float
    var bands: [HeadphoneEQBand]

    func clamped() -> HeadphoneProfile {
        HeadphoneProfile(
            id: id,
            displayName: displayName,
            preamp: min(max(preamp, -24), 0),
            bands: bands.map { $0.clamped() }
        )
    }

    /// Starting curve for UGREEN HiTune T3 Pro (bass-heavy TWS).
    static let t3Pro = HeadphoneProfile(
        id: "t3pro",
        displayName: "UGREEN HiTune T3 Pro",
        preamp: -3,
        bands: [
            HeadphoneEQBand(id: 0, kind: .lowShelf, frequency: 80, gain: -6, bandwidth: 0.7),
            HeadphoneEQBand(id: 1, kind: .parametric, frequency: 250, gain: -2, bandwidth: 1.0),
            HeadphoneEQBand(id: 2, kind: .parametric, frequency: 1_500, gain: 2.5, bandwidth: 0.9),
            HeadphoneEQBand(id: 3, kind: .parametric, frequency: 6_000, gain: -1.5, bandwidth: 0.8)
        ]
    )

    /// Starting curve for wired in-ears such as EH494 / External Headphones.
    static let wiredJack = HeadphoneProfile(
        id: "wired",
        displayName: "Tai dây (EH494)",
        preamp: -1,
        bands: [
            HeadphoneEQBand(id: 0, kind: .lowShelf, frequency: 80, gain: 1.5, bandwidth: 0.7),
            HeadphoneEQBand(id: 1, kind: .parametric, frequency: 3_500, gain: -2, bandwidth: 0.9),
            HeadphoneEQBand(id: 2, kind: .parametric, frequency: 1_500, gain: 0.5, bandwidth: 1.0),
            HeadphoneEQBand(id: 3, kind: .parametric, frequency: 8_000, gain: -0.5, bandwidth: 0.8)
        ]
    )

    static let catalog: [HeadphoneProfile] = [.t3Pro, .wiredJack]

    static func builtIn(id: String) -> HeadphoneProfile? {
        catalog.first { $0.id == id }
    }
}

/// How the current CoreAudio output should be treated for EQ.
enum HeadphoneEQMatch: Equatable, Sendable {
    case bypassSpeakers
    case t3Pro
    case wiredJack
    case unknownHeadphones

    var suggestedProfileID: String? {
        switch self {
        case .bypassSpeakers:
            return nil
        case .t3Pro:
            return HeadphoneProfile.t3Pro.id
        case .wiredJack, .unknownHeadphones:
            return HeadphoneProfile.wiredJack.id
        }
    }

    var shouldApplyEQ: Bool {
        self != .bypassSpeakers
    }
}

enum HeadphoneEQMatcher {
    /// Resolves a device to an EQ lane using transport + name. UID overrides live in `HeadphoneEQStore`.
    static func match(_ device: AudioDevice) -> HeadphoneEQMatch {
        let name = device.name.lowercased()
        if isBuiltInSpeakers(device) {
            return .bypassSpeakers
        }
        if device.transportType == .airPlay || device.transportType == .displayPort {
            return .bypassSpeakers
        }
        if name.contains("airpods") {
            return .bypassSpeakers
        }
        if name.contains("ugreen") || name.contains("hitune") || name.contains("t3 pro") || name.contains("t3pro") {
            return .t3Pro
        }
        if name.contains("eh494") || name.contains("external headphones") || name.contains("headphones")
            || name.contains("tai nghe") || name.contains("headphone") {
            return .wiredJack
        }
        if device.transportType == .bluetooth || device.transportType == .usb {
            return .unknownHeadphones
        }
        return .bypassSpeakers
    }

    static func isBuiltInSpeakers(_ device: AudioDevice) -> Bool {
        guard device.transportType == .builtIn else { return false }
        let name = device.name.lowercased()
        if name.contains("headphone") || name.contains("tai nghe") || name.contains("eh494") {
            return false
        }
        return name.contains("speaker") || name.contains("macbook") || name.contains("built-in output")
            || name.contains("loa")
    }
}
