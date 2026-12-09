import Foundation

/// Current playback state of a media track.
enum PlaybackState: String, Sendable, Equatable {
    case playing
    case paused
    case stopped
}

/// Origin application or web service of a media track.
enum MediaSource: String, Sendable, Equatable {
    case youtube = "YouTube"
    case youtubeMusic = "YT Music"
    case spotify = "Spotify"
    case appleMusic = "Apple Music"
    case other = "Media"
}

/// Control commands dispatched from the Notch UI to the active `MediaProvider`.
enum MediaCommand: Sendable, Equatable {
    case togglePlayPause
    case nextTrack
    case previousTrack
}

/// Normalized metadata for the currently playing or paused track.
struct MediaTrack: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let artist: String
    let album: String?
    let artworkURL: URL?
    let duration: TimeInterval
    let elapsedTime: TimeInterval
    let playbackState: PlaybackState
    let source: MediaSource
    let browserBundleID: String?

    var isPlaying: Bool {
        playbackState == .playing
    }
}
