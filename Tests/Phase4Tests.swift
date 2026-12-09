import Foundation
import Testing
@testable import NotchIsland

private struct MockRunningApps: RunningAppsProviding {
    let bundles: Set<String>
    func runningBundleIdentifiers() async -> Set<String> { bundles }
}

private final class MockScriptExecutor: ScriptExecuting, @unchecked Sendable {
    var handler: @Sendable (String) -> String?
    private(set) var executedScripts: [String] = []
    private let lock = NSLock()

    init(handler: @escaping @Sendable (String) -> String?) {
        self.handler = handler
    }

    func execute(source: String) async -> String? {
        lock.withLock { executedScripts.append(source) }
        return handler(source)
    }
}

private final class MockMediaProvider: MediaProvider, @unchecked Sendable {
    let priority: Int
    var track: MediaTrack?
    private(set) var lastCommand: MediaCommand?

    init(priority: Int, track: MediaTrack?) {
        self.priority = priority
        self.track = track
    }

    func fetchCurrentTrack() async -> MediaTrack? { track }

    func sendCommand(_ command: MediaCommand) async -> Bool {
        lastCommand = command
        return true
    }
}

@Suite("Phase 4 — YouTube & YouTube Music Now Playing")
struct Phase4Tests {
    // MARK: - BrowserMediaParser Tests

    @Test("Parses YouTube watch URL and cleans title with thumbnail URL")
    func parseYouTubeWatchTab() {
        let track = BrowserMediaParser.parseTab(
            urlString: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s",
            title: "Rick Astley - Never Gonna Give You Up - YouTube",
            browserBundleID: "com.google.Chrome"
        )

        #expect(track != nil)
        #expect(track?.id == "dQw4w9WgXcQ")
        #expect(track?.artist == "Rick Astley")
        #expect(track?.title == "Never Gonna Give You Up")
        #expect(track?.source == .youtube)
        #expect(track?.artworkURL?.absoluteString == "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")
    }

    @Test("Parses YouTube Music watch URL and ignores non-watch browse pages")
    func parseYouTubeMusicAndIgnoreBrowse() {
        let playing = BrowserMediaParser.parseTab(
            urlString: "https://music.youtube.com/watch?v=abc123XYZ&list=RDAMVM",
            title: "Lofi Chill Beats - YouTube Music",
            browserBundleID: "company.thebrowser.Browser"
        )
        #expect(playing?.source == .youtubeMusic)
        #expect(playing?.title == "Lofi Chill Beats")
        #expect(playing?.artist == "YT Music")

        let homePage = BrowserMediaParser.parseTab(
            urlString: "https://music.youtube.com/",
            title: "YouTube Music",
            browserBundleID: "com.google.Chrome"
        )
        #expect(homePage == nil)

        let unrelated = BrowserMediaParser.parseTab(
            urlString: "https://github.com/TheBoredTeam/boring.notch",
            title: "boring.notch",
            browserBundleID: "com.google.Chrome"
        )
        #expect(unrelated == nil)
    }

    @Test("Parses rich MediaSession JSON payload when JS Apple Events is enabled")
    func parseJSMediaSessionPayload() {
        let json = """
        {"title":"Chạy Ngay Đi","artist":"Sơn Tùng M-TP","album":"Single","artwork":"https://lh3.googleusercontent.com/art.jpg","paused":true,"currentTime":45.5,"duration":248.0}
        """
        let track = BrowserMediaParser.parseJSPayload(
            json,
            tabURL: "https://music.youtube.com/watch?v=xxyyzz",
            browserBundleID: "com.google.Chrome"
        )

        #expect(track?.title == "Chạy Ngay Đi")
        #expect(track?.artist == "Sơn Tùng M-TP")
        #expect(track?.playbackState == .paused)
        #expect(track?.isPlaying == false)
        #expect(track?.elapsedTime == 45.5)
        #expect(track?.duration == 248.0)
        #expect(track?.artworkURL?.absoluteString == "https://lh3.googleusercontent.com/art.jpg")
    }

    // MARK: - BrowserMediaProvider Guards & Fallback

    @Test("BrowserMediaProvider skips AppleScript when no supported browser is running")
    func skipsIdleBrowsers() async {
        let executor = MockScriptExecutor { _ in
            Issue.record("AppleScript should not execute when no browser is running")
            return nil
        }
        let provider = BrowserMediaProvider(
            scriptRunner: executor,
            runningAppsProvider: MockRunningApps(bundles: ["com.apple.finder"])
        )

        let track = await provider.fetchCurrentTrack()
        #expect(track == nil)
        #expect(executor.executedScripts.isEmpty)
    }

    @Test("BrowserMediaProvider falls back to tab title when JS execution is disabled")
    func fallsBackWhenJSDisabled() async {
        final class Flag: @unchecked Sendable { var running = true }
        let flag = Flag()
        let executor = MockScriptExecutor { script in
            if script.contains("execute ") {
                return nil // Simulates "Allow JavaScript from Apple Events" disabled.
            }
            return "https://music.youtube.com/watch?v=998877|||Nơi Này Có Anh - Sơn Tùng M-TP - YouTube Music"
        }
        let provider = BrowserMediaProvider(
            scriptRunner: executor,
            runningAppsProvider: MockRunningApps(bundles: ["com.google.Chrome"]),
            audioRunningChecker: { flag.running }
        )

        let playingTrack = await provider.fetchCurrentTrack()
        #expect(playingTrack?.id == "998877")
        #expect(playingTrack?.source == .youtubeMusic)
        #expect(playingTrack?.artist == "Nơi Này Có Anh")
        #expect(playingTrack?.title == "Sơn Tùng M-TP")
        #expect(playingTrack?.isPlaying == true)

        // When user pauses directly in browser, CoreAudio running state flips to false -> synced!
        flag.running = false
        let pausedTrack = await provider.fetchCurrentTrack()
        #expect(pausedTrack?.isPlaying == false)
    }

    @Test("BrowserMediaProvider detects YouTube playing in Cốc Cốc background tab and targets it for commands")
    func detectsCocCocBackgroundTab() async {
        let executor = MockScriptExecutor { script in
            #expect(script.contains("com.coccoc.Coccoc"))
            if script.contains("navigator.mediaSession") {
                return #"{"title":"Cứ Đi Rồi Sẽ Đến Remix","artist":"TD Remix","paused":false,"currentTime":12,"duration":210}"#
            }
            if script.contains("v.paused?v.play():v.pause()") {
                return "ok"
            }
            return "https://www.youtube.com/watch?v=RDJ9b92enXr_w|||Cứ Đi Rồi Sẽ Đến Remix - TD Remix - YouTube|||bg"
        }
        let provider = BrowserMediaProvider(
            scriptRunner: executor,
            runningAppsProvider: MockRunningApps(bundles: ["com.coccoc.Coccoc"])
        )

        let track = await provider.fetchCurrentTrack()
        #expect(track?.id == "RDJ9b92enXr_w")
        #expect(track?.source == .youtube)
        #expect(track?.browserBundleID == "com.coccoc.Coccoc")
        #expect(track?.artist == "TD Remix")
        #expect(track?.title == "Cứ Đi Rồi Sẽ Đến Remix")

        let sent = await provider.sendCommand(.togglePlayPause)
        #expect(sent == true)
        #expect(executor.executedScripts.last?.contains("RDJ9b92enXr_w") == true)
    }

    // MARK: - NowPlayingManager Priority & Commands

    @Test("NowPlayingManager picks highest priority provider and dispatches commands")
    @MainActor
    func managerPriorityAndCommands() async {
        let browserTrack = MediaTrack(
            id: "yt-1",
            title: "Song A",
            artist: "YouTube",
            album: nil,
            artworkURL: nil,
            duration: 180,
            elapsedTime: 10,
            playbackState: .playing,
            source: .youtubeMusic,
            browserBundleID: "com.google.Chrome"
        )
        let spotifyTrack = MediaTrack(
            id: "sp-1",
            title: "Song B",
            artist: "Spotify",
            album: nil,
            artworkURL: nil,
            duration: 200,
            elapsedTime: 20,
            playbackState: .paused,
            source: .spotify,
            browserBundleID: nil
        )

        let high = MockMediaProvider(priority: 100, track: browserTrack)
        let low = MockMediaProvider(priority: 50, track: spotifyTrack)
        let manager = NowPlayingManager(providers: [low, high])

        await manager.refreshNowPlaying()
        #expect(manager.currentTrack?.id == "yt-1")
        #expect(manager.isPlaying == true)
        #expect(manager.displayElapsedTime == 10)

        await manager.sendCommand(.nextTrack)
        #expect(high.lastCommand == .nextTrack)
        #expect(low.lastCommand == nil)

        // When all providers stop returning tracks, manager clears state cleanly.
        high.track = nil
        low.track = nil
        await manager.refreshNowPlaying()
        #expect(manager.currentTrack == nil)
        #expect(manager.isPlaying == false)
        #expect(manager.displayElapsedTime == 0)

        manager.setSuspended(true)
        #expect(manager.isSuspended == true)
        manager.setSuspended(false)
        #expect(manager.isSuspended == false)
    }

    @Test("BrowserAppleEventsConfigurator prioritizes default Chromium browser and deduplicates installed browsers")
    func configuratorResolvesTargets() {
        let targets = BrowserAppleEventsConfigurator.resolveTargetBundleIDs(
            defaultBrowserBundleID: "com.coccoc.Coccoc",
            installedCheck: { id in
                id == "com.coccoc.Coccoc" || id == "com.google.Chrome"
            }
        )
        #expect(targets == ["com.coccoc.Coccoc", "com.google.Chrome"])

        let safariDefaultTargets = BrowserAppleEventsConfigurator.resolveTargetBundleIDs(
            defaultBrowserBundleID: "com.apple.Safari",
            installedCheck: { id in id == "com.brave.Browser" }
        )
        #expect(safariDefaultTargets == ["com.brave.Browser"])
    }
}
