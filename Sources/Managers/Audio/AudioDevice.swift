import CoreAudio
import Foundation

/// Categorizes the physical or virtual transport of an audio output device.
enum AudioTransportType: String, Sendable, Equatable {
    case builtIn
    case bluetooth
    case usb
    case displayPort
    case airPlay
    case virtual
    case unknown

    /// Maps a CoreAudio `kAudioDeviceTransportType*` constant to `AudioTransportType`.
    static func from(coreAudioTransport: UInt32) -> AudioTransportType {
        switch coreAudioTransport {
        case kAudioDeviceTransportTypeBuiltIn:
            return .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return .bluetooth
        case kAudioDeviceTransportTypeUSB:
            return .usb
        case kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI:
            return .displayPort
        case kAudioDeviceTransportTypeAirPlay:
            return .airPlay
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate:
            return .virtual
        default:
            return .unknown
        }
    }
}

/// Represents a macOS audio output device identified persistently by its CoreAudio `uid`.
struct AudioDevice: Identifiable, Sendable, Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transportType: AudioTransportType
    let isDefaultOutput: Bool

    /// Returns an appropriate SF Symbol name based on device name and transport type.
    var symbolName: String {
        let lower = name.lowercased()
        if lower.contains("airpods pro") || lower.contains("airpods") {
            return "airpodspro"
        }
        if lower.contains("headphone") || lower.contains("tai nghe") || transportType == .bluetooth {
            return "headphones"
        }
        switch transportType {
        case .builtIn:
            return "laptopcomputer"
        case .bluetooth:
            return "headphones"
        case .usb:
            return "cable.connector"
        case .displayPort:
            return "display"
        case .airPlay:
            return "airplayaudio"
        case .virtual:
            return "waveform"
        case .unknown:
            return "speaker.wave.2.fill"
        }
    }
}
