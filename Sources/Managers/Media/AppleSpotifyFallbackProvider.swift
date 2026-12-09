import Foundation

/// Optional secondary `MediaProvider` for Spotify and Apple Music when running.
final class AppleSpotifyFallbackProvider: MediaProvider, @unchecked Sendable {
    // MARK: - Properties

    let priority: Int = 50
    private let scriptRunner: ScriptExecuting
    private let runningAppsProvider: RunningAppsProviding

    // MARK: - Lifecycle

    init(
        scriptRunner: ScriptExecuting = AppleScriptRunner.shared,
        runningAppsProvider: RunningAppsProviding = WorkspaceRunningAppsProvider()
    ) {
        self.scriptRunner = scriptRunner
        self.runningAppsProvider = runningAppsProvider
    }

    // MARK: - MediaProvider

    func fetchCurrentTrack() async -> MediaTrack? {
        let running = await runningAppsProvider.runningBundleIdentifiers()

        if running.contains("com.spotify.client"),
           let track = await fetchSpotify() {
            return track
        }

        if running.contains("com.apple.Music"),
           let track = await fetchAppleMusic() {
            return track
        }

        return nil
    }

    func sendCommand(_ command: MediaCommand) async -> Bool {
        let running = await runningAppsProvider.runningBundleIdentifiers()
        let targetApp: String?
        if running.contains("com.spotify.client") {
            targetApp = "Spotify"
        } else if running.contains("com.apple.Music") {
            targetApp = "Music"
        } else {
            targetApp = nil
        }

        guard let targetApp else { return false }
        let verb: String
        switch command {
        case .togglePlayPause: verb = "playpause"
        case .nextTrack: verb = "next track"
        case .previousTrack: verb = "previous track"
        }

        let script = """
        tell application "\(targetApp)" to \(verb)
        """
        _ = await scriptRunner.execute(source: script)
        return true
    }

    // MARK: - Private Queries

    private func fetchSpotify() async -> MediaTrack? {
        let script = """
        tell application "Spotify"
            if player state is stopped then return ""
            return (name of current track) & "|||" & (artist of current track) & "|||" & (player state as text) & "|||" & (artwork url of current track) & "|||" & (player position as text) & "|||" & ((duration of current track) / 1000 as text)
        end tell
        """
        guard let raw = await scriptRunner.execute(source: script), !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "|||")
        guard parts.count >= 6 else { return nil }

        let state: PlaybackState = parts[2].lowercased().contains("playing") ? .playing : .paused
        return MediaTrack(
            id: "spotify:\(parts[0]):\(parts[1])",
            title: parts[0],
            artist: parts[1],
            album: nil,
            artworkURL: URL(string: parts[3]),
            duration: Double(parts[5]) ?? 0,
            elapsedTime: Double(parts[4]) ?? 0,
            playbackState: state,
            source: .spotify,
            browserBundleID: nil
        )
    }

    private func fetchAppleMusic() async -> MediaTrack? {
        let script = """
        tell application "Music"
            if player state is stopped then return ""
            return (name of current track) & "|||" & (artist of current track) & "|||" & (player state as text) & "|||" & (player position as text) & "|||" & (duration of current track as text)
        end tell
        """
        guard let raw = await scriptRunner.execute(source: script), !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "|||")
        guard parts.count >= 5 else { return nil }

        let state: PlaybackState = parts[2].lowercased().contains("playing") ? .playing : .paused
        return MediaTrack(
            id: "applemusic:\(parts[0]):\(parts[1])",
            title: parts[0],
            artist: parts[1],
            album: nil,
            artworkURL: nil,
            duration: Double(parts[4]) ?? 0,
            elapsedTime: Double(parts[3]) ?? 0,
            playbackState: state,
            source: .appleMusic,
            browserBundleID: nil
        )
    }
}
