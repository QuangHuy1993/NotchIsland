import AppKit
import Foundation
import Observation

/// Orchestrates media providers (prioritizing YouTube & YouTube Music), artwork caching, and playback controls.
@MainActor
@Observable
final class NowPlayingManager {
    // MARK: - Properties

    private let providers: [MediaProvider]
    private let artworkCache = ArtworkCache()
    private weak var activeProvider: MediaProvider?

    private(set) var currentTrack: MediaTrack?
    private(set) var artworkImage: NSImage?
    private(set) var displayElapsedTime: TimeInterval = 0
    private(set) var isSuspended = false

    var isPlaying: Bool {
        currentTrack?.isPlaying ?? false
    }

    @ObservationIgnored private let lifecycleToken = LifecycleToken()

    private final class LifecycleToken: @unchecked Sendable {
        var pollTask: Task<Void, Never>?
        var elapsedTask: Task<Void, Never>?
        var spotifyObserver: NSObjectProtocol?
        var musicObserver: NSObjectProtocol?

        func invalidate() {
            pollTask?.cancel()
            pollTask = nil
            elapsedTask?.cancel()
            elapsedTask = nil

            let center = DistributedNotificationCenter.default()
            if let spotifyObserver {
                center.removeObserver(spotifyObserver)
                self.spotifyObserver = nil
            }
            if let musicObserver {
                center.removeObserver(musicObserver)
                self.musicObserver = nil
            }
        }
    }

    // MARK: - Lifecycle

    init(providers: [MediaProvider] = [BrowserMediaProvider(), AppleSpotifyFallbackProvider()]) {
        self.providers = providers.sorted { $0.priority > $1.priority }
    }

    deinit {
        lifecycleToken.invalidate()
    }

    // MARK: - Public Methods

    /// Starts smart polling and distributed playback notification observers.
    func start() {
        registerDistributedObservers()
        startSmartPolling()
        Task { [weak self] in
            await self?.refreshNowPlaying()
        }
    }

    /// Stops all polling tasks and observers cleanly.
    func teardown() {
        lifecycleToken.invalidate()
    }

    /// Suspends or resumes background polling (used when entering/exiting fullscreen or sleep).
    func setSuspended(_ suspended: Bool) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        if suspended {
            lifecycleToken.pollTask?.cancel()
            lifecycleToken.pollTask = nil
            lifecycleToken.elapsedTask?.cancel()
            lifecycleToken.elapsedTask = nil
        } else {
            startSmartPolling()
            if isPlaying {
                startElapsedTicker()
            }
            Task { [weak self] in
                await self?.refreshNowPlaying()
            }
        }
    }

    /// Queries providers in priority order and updates `currentTrack` and artwork.
    func refreshNowPlaying() async {
        var matchedTrack: MediaTrack?
        var matchedProvider: MediaProvider?

        for provider in providers {
            if let track = await provider.fetchCurrentTrack() {
                matchedTrack = track
                matchedProvider = provider
                break
            }
        }

        activeProvider = matchedProvider
        applyTrackUpdate(matchedTrack)
    }

    /// Dispatches a playback command to the active provider and refreshes immediately.
    func sendCommand(_ command: MediaCommand) async {
        guard let provider = activeProvider else { return }
        _ = await provider.sendCommand(command)
        // Allow browser/CoreAudio a brief moment to settle, then sync twice so state never lags.
        try? await Task.sleep(for: .milliseconds(250))
        await refreshNowPlaying()
        try? await Task.sleep(for: .milliseconds(500))
        await refreshNowPlaying()
    }

    // MARK: - Private Helpers

    private func applyTrackUpdate(_ track: MediaTrack?) {
        let previousURL = currentTrack?.artworkURL
        let wasPlaying = isPlaying

        currentTrack = track
        if let track {
            displayElapsedTime = track.elapsedTime
            if track.artworkURL != previousURL {
                loadArtwork(for: track.artworkURL)
            }
        } else {
            displayElapsedTime = 0
            artworkImage = nil
        }

        if isPlaying && !wasPlaying {
            startElapsedTicker()
        } else if !isPlaying {
            lifecycleToken.elapsedTask?.cancel()
            lifecycleToken.elapsedTask = nil
        }
    }

    private func loadArtwork(for url: URL?) {
        guard let url else {
            artworkImage = nil
            return
        }
        if let cached = artworkCache.cachedImage(for: url) {
            artworkImage = cached
            return
        }
        Task { [weak self] in
            guard let self else { return }
            let image = await self.artworkCache.loadImage(from: url)
            if self.currentTrack?.artworkURL == url {
                self.artworkImage = image
            }
        }
    }

    private func startSmartPolling() {
        lifecycleToken.pollTask?.cancel()
        lifecycleToken.pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval: Duration = self.currentTrack != nil ? .milliseconds(1500) : .seconds(3)
                do {
                    try await Task.sleep(for: interval)
                    guard !Task.isCancelled else { return }
                    await self.refreshNowPlaying()
                } catch {
                    return
                }
            }
        }
    }

    private func startElapsedTicker() {
        lifecycleToken.elapsedTask?.cancel()
        lifecycleToken.elapsedTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self, let track = self.currentTrack, track.isPlaying else {
                        return
                    }
                    if track.duration > 0 {
                        self.displayElapsedTime = min(track.duration, self.displayElapsedTime + 1)
                    } else {
                        self.displayElapsedTime += 1
                    }
                } catch {
                    return
                }
            }
        }
    }

    private func registerDistributedObservers() {
        let center = DistributedNotificationCenter.default()
        if lifecycleToken.spotifyObserver == nil {
            lifecycleToken.spotifyObserver = center.addObserver(
                forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    await self?.refreshNowPlaying()
                }
            }
        }
        if lifecycleToken.musicObserver == nil {
            lifecycleToken.musicObserver = center.addObserver(
                forName: NSNotification.Name("com.apple.Music.playerInfo"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    await self?.refreshNowPlaying()
                }
            }
        }
    }
}
