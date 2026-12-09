import Foundation

/// Protocol implemented by each media source (Browser YouTube/YT Music, Desktop YT Music, Spotify/Apple Music).
protocol MediaProvider: AnyObject, Sendable {
    /// Higher priority providers win when multiple sources are active simultaneously.
    var priority: Int { get }

    /// Fetches the current track from this provider, or `nil` if nothing relevant is open/playing.
    func fetchCurrentTrack() async -> MediaTrack?

    /// Executes a playback control command on this provider.
    func sendCommand(_ command: MediaCommand) async -> Bool
}
