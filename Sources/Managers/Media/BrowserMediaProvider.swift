import AppKit
import Foundation

/// Pure parser for YouTube / YouTube Music browser tab URLs, titles, and JS MediaSession payloads.
enum BrowserMediaParser {
    private struct JSMediaPayload: Decodable {
        let title: String?
        let artist: String?
        let album: String?
        let artwork: String?
        let paused: Bool?
        let currentTime: Double?
        let duration: Double?
    }

    /// Parses a JSON string returned by the injected `navigator.mediaSession` + `<video>` JS snippet.
    static func parseJSPayload(
        _ jsonString: String,
        tabURL: String,
        browserBundleID: String
    ) -> MediaTrack? {
        guard let data = jsonString.data(using: .utf8),
              let payload = try? JSONDecoder().decode(JSMediaPayload.self, from: data),
              let rawTitle = payload.title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawTitle.isEmpty
        else {
            return nil
        }

        let source = detectSource(from: tabURL)
        let videoID = extractYouTubeVideoID(from: tabURL)
        let artworkURL = payload.artwork.flatMap(URL.init(string:))
            ?? videoID.flatMap { URL(string: "https://i.ytimg.com/vi/\($0)/hqdefault.jpg") }

        let state: PlaybackState = (payload.paused ?? false) ? .paused : .playing
        let artist = payload.artist?.trimmingCharacters(in: .whitespacesAndNewlines)

        return MediaTrack(
            id: videoID ?? "\(source.rawValue):\(rawTitle)",
            title: rawTitle,
            artist: (artist?.isEmpty == false ? artist! : source.rawValue),
            album: payload.album,
            artworkURL: artworkURL,
            duration: max(0, payload.duration ?? 0),
            elapsedTime: max(0, payload.currentTime ?? 0),
            playbackState: state,
            source: source,
            browserBundleID: browserBundleID
        )
    }

    /// Parses a browser tab URL + title when JS Apple Events is disabled or tab is in the background.
    static func parseTab(
        urlString: String,
        title rawTitle: String,
        browserBundleID: String
    ) -> MediaTrack? {
        guard let source = detectMediaSourceIfWatchURL(urlString) else {
            return nil
        }

        let videoID = extractYouTubeVideoID(from: urlString)
        let cleanedTitle = rawTitle
            .replacingOccurrences(of: " - YouTube Music", with: "")
            .replacingOccurrences(of: " - YouTube", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanedTitle.isEmpty else { return nil }

        let (artist, title) = splitArtistAndTitle(cleanedTitle, defaultArtist: source.rawValue)
        let artworkURL = videoID.flatMap { URL(string: "https://i.ytimg.com/vi/\($0)/hqdefault.jpg") }

        return MediaTrack(
            id: videoID ?? "\(source.rawValue):\(title)",
            title: title,
            artist: artist,
            album: nil,
            artworkURL: artworkURL,
            duration: 0,
            elapsedTime: 0,
            playbackState: .playing,
            source: source,
            browserBundleID: browserBundleID
        )
    }

    /// Extracts the `v` query parameter from a YouTube / YouTube Music watch URL.
    static func extractYouTubeVideoID(from urlString: String) -> String? {
        guard let components = URLComponents(string: urlString),
              let host = components.host?.lowercased(),
              host.contains("youtube.com") || host.contains("youtu.be")
        else {
            return nil
        }

        if host.contains("youtu.be") {
            let trimmed = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return trimmed.isEmpty ? nil : trimmed
        }

        return components.queryItems?.first(where: { $0.name == "v" })?.value
    }

    // MARK: - Private Helpers

    private static func detectMediaSourceIfWatchURL(_ urlString: String) -> MediaSource? {
        guard let components = URLComponents(string: urlString),
              let host = components.host?.lowercased()
        else {
            return nil
        }

        if host.contains("music.youtube.com") {
            return extractYouTubeVideoID(from: urlString) != nil ? .youtubeMusic : nil
        }
        if host.contains("youtube.com") && components.path.contains("/watch") {
            return extractYouTubeVideoID(from: urlString) != nil ? .youtube : nil
        }
        if host.contains("youtu.be") && extractYouTubeVideoID(from: urlString) != nil {
            return .youtube
        }
        return nil
    }

    private static func detectSource(from urlString: String) -> MediaSource {
        urlString.lowercased().contains("music.youtube.com") ? .youtubeMusic : .youtube
    }

    private static func splitArtistAndTitle(_ text: String, defaultArtist: String) -> (artist: String, title: String) {
        let parts = text.components(separatedBy: " - ")
        if parts.count >= 2 {
            let artist = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let title = parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !artist.isEmpty && !title.isEmpty {
                return (artist, title)
            }
        }
        return (defaultArtist, text)
    }
}

/// Primary `MediaProvider` targeting YouTube & YouTube Music across Cốc Cốc, Chrome, Arc, Safari, Brave, and Edge.
final class BrowserMediaProvider: MediaProvider, @unchecked Sendable {
    // MARK: - Browser Definitions

    private struct BrowserSpec: Sendable {
        let bundleID: String
        let isSafari: Bool
    }

    private static let supportedBrowsers: [BrowserSpec] = [
        BrowserSpec(bundleID: "com.coccoc.Coccoc", isSafari: false),
        BrowserSpec(bundleID: "com.google.Chrome", isSafari: false),
        BrowserSpec(bundleID: "company.thebrowser.Browser", isSafari: false),
        BrowserSpec(bundleID: "com.apple.Safari", isSafari: true),
        BrowserSpec(bundleID: "com.brave.Browser", isSafari: false),
        BrowserSpec(bundleID: "com.microsoft.edgemac", isSafari: false)
    ]

    // MARK: - Properties

    private let priorityValue: Int = 100
    var priority: Int { priorityValue }
    private let scriptRunner: ScriptExecuting
    private let runningAppsProvider: RunningAppsProviding
    private let audioRunningChecker: @Sendable () -> Bool
    private let lock = NSLock()
    private var lastActiveBrowser: BrowserSpec?
    private var lastMatchedTabURL: String?
    private var lastJSSupported: Bool = false

    // MARK: - Lifecycle

    init(
        scriptRunner: ScriptExecuting = AppleScriptRunner.shared,
        runningAppsProvider: RunningAppsProviding = WorkspaceRunningAppsProvider(),
        audioRunningChecker: @escaping @Sendable () -> Bool = { CoreAudioHardwareBackend().isDefaultOutputAudioRunning() }
    ) {
        self.scriptRunner = scriptRunner
        self.runningAppsProvider = runningAppsProvider
        self.audioRunningChecker = audioRunningChecker
    }

    // MARK: - MediaProvider

    func fetchCurrentTrack() async -> MediaTrack? {
        let running = await runningAppsProvider.runningBundleIdentifiers()
        let activeBrowsers = Self.supportedBrowsers.filter { running.contains($0.bundleID) }
        guard !activeBrowsers.isEmpty else { return nil }

        for browser in activeBrowsers {
            if let track = await queryBrowser(browser) {
                lock.withLock {
                    lastActiveBrowser = browser
                }
                return track
            }
        }
        return nil
    }

    func sendCommand(_ command: MediaCommand) async -> Bool {
        let (browser, tabURL, jsOK) = lock.withLock { (lastActiveBrowser, lastMatchedTabURL, lastJSSupported) }
        if let browser, jsOK {
            let js = jsCommandScript(for: command)
            let appleScript = executeJSOnMatchedTabScript(
                bundleID: browser.bundleID,
                isSafari: browser.isSafari,
                targetURL: tabURL,
                js: js
            )
            if let result = await scriptRunner.execute(source: appleScript), result == "ok" {
                return true
            }
        }
        return await dispatchSystemMediaKey(command)
    }

    // MARK: - Private Query Helpers

    private func queryBrowser(_ browser: BrowserSpec) async -> MediaTrack? {
        let tabScript = mediaTabScanScript(bundleID: browser.bundleID, isSafari: browser.isSafari)
        guard let rawTab = await scriptRunner.execute(source: tabScript) else { return nil }

        let parts = rawTab.components(separatedBy: "|||")
        guard parts.count >= 2 else { return nil }
        let tabURL = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let tabTitle = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)

        guard let fallbackTrack = BrowserMediaParser.parseTab(
            urlString: tabURL,
            title: tabTitle,
            browserBundleID: browser.bundleID
        ) else {
            return nil
        }

        lock.withLock {
            lastMatchedTabURL = tabURL
        }

        // Try rich JS metadata + exact playback state on the matched tab (foreground OR background).
        let jsScript = executeJSOnMatchedTabScript(
            bundleID: browser.bundleID,
            isSafari: browser.isSafari,
            targetURL: tabURL,
            js: Self.mediaSessionJS
        )
        if let json = await scriptRunner.execute(source: jsScript),
           let richTrack = BrowserMediaParser.parseJSPayload(json, tabURL: tabURL, browserBundleID: browser.bundleID) {
            lock.withLock { lastJSSupported = true }
            return richTrack
        }

        lock.withLock { lastJSSupported = false }
        let isRunning = audioRunningChecker()
        return MediaTrack(
            id: fallbackTrack.id,
            title: fallbackTrack.title,
            artist: fallbackTrack.artist,
            album: fallbackTrack.album,
            artworkURL: fallbackTrack.artworkURL,
            duration: fallbackTrack.duration,
            elapsedTime: fallbackTrack.elapsedTime,
            playbackState: isRunning ? .playing : .paused,
            source: fallbackTrack.source,
            browserBundleID: fallbackTrack.browserBundleID
        )
    }

    /// Scans the active tab first, then falls back to any open YouTube / YouTube Music tab in background tabs/windows.
    private func mediaTabScanScript(bundleID: String, isSafari: Bool) -> String {
        if isSafari {
            return """
            tell application id "\(bundleID)"
                if (count of windows) > 0 then
                    set t to current tab of front window
                    set u to URL of t
                    if u contains "youtube.com/watch" or u contains "music.youtube.com/watch" then
                        return u & "|||" & (name of t) & "|||active"
                    end if
                    repeat with w in windows
                        repeat with bgTab in tabs of w
                            set bgURL to URL of bgTab
                            if bgURL contains "youtube.com/watch" or bgURL contains "music.youtube.com/watch" then
                                return bgURL & "|||" & (name of bgTab) & "|||bg"
                            end if
                        end repeat
                    end repeat
                end if
            end tell
            """
        }
        return """
        tell application id "\(bundleID)"
            if (count of windows) > 0 then
                set t to active tab of front window
                set u to URL of t
                if u contains "youtube.com/watch" or u contains "music.youtube.com/watch" then
                    return u & "|||" & (title of t) & "|||active"
                end if
                repeat with w in windows
                    repeat with bgTab in tabs of w
                        set bgURL to URL of bgTab
                        if bgURL contains "youtube.com/watch" or bgURL contains "music.youtube.com/watch" then
                            return bgURL & "|||" & (title of bgTab) & "|||bg"
                        end if
                    end repeat
                end repeat
            end if
        end tell
        """
    }

    private func executeJSOnMatchedTabScript(
        bundleID: String,
        isSafari: Bool,
        targetURL: String?,
        js: String
    ) -> String {
        let escapedJS = js.replacingOccurrences(of: "\"", with: "\\\"")
        let escapedURL = (targetURL ?? "").replacingOccurrences(of: "\"", with: "\\\"")
        if isSafari {
            return """
            tell application id "\(bundleID)"
                if (count of windows) > 0 then
                    if "\(escapedURL)" is not "" then
                        repeat with w in windows
                            repeat with t in tabs of w
                                if (URL of t) is "\(escapedURL)" then
                                    return do JavaScript "\(escapedJS)" in t
                                end if
                            end repeat
                        end repeat
                    end if
                    return do JavaScript "\(escapedJS)" in current tab of front window
                end if
            end tell
            """
        }
        return """
        tell application id "\(bundleID)"
            if (count of windows) > 0 then
                if "\(escapedURL)" is not "" then
                    repeat with w in windows
                        repeat with t in tabs of w
                            if (URL of t) is "\(escapedURL)" then
                                return execute t javascript "\(escapedJS)"
                            end if
                        end repeat
                    end repeat
                end if
                return execute active tab of front window javascript "\(escapedJS)"
            end if
        end tell
        """
    }

    private func jsCommandScript(for command: MediaCommand) -> String {
        switch command {
        case .togglePlayPause:
            return "(function(){const v=document.querySelector('video');if(v){v.paused?v.play():v.pause();return 'ok';}return 'none';})()"
        case .nextTrack:
            return "(function(){const b=document.querySelector('.ytp-next-button,.next-button');if(b){b.click();return 'ok';}return 'none';})()"
        case .previousTrack:
            return "(function(){const b=document.querySelector('.ytp-prev-button,.previous-button');if(b){b.click();return 'ok';}return 'none';})()"
        }
    }

    private static let mediaSessionJS = """
    (function(){
      const v=document.querySelector('video');
      const m=navigator.mediaSession&&navigator.mediaSession.metadata;
      const art=m&&m.artwork&&m.artwork.length?m.artwork[m.artwork.length-1].src:null;
      return JSON.stringify({
        title: m?m.title:document.title,
        artist: m?m.artist:null,
        album: m?m.album:null,
        artwork: art,
        paused: v?v.paused:false,
        currentTime: v?v.currentTime:0,
        duration: v&&isFinite(v.duration)?v.duration:0
      });
    })()
    """

    @MainActor
    private func dispatchSystemMediaKey(_ command: MediaCommand) -> Bool {
        if sendMediaRemoteCommand(command) {
            return true
        }

        let keyCode: Int32
        switch command {
        case .togglePlayPause: keyCode = 16 // NX_KEYTYPE_PLAY
        case .nextTrack: keyCode = 17       // NX_KEYTYPE_NEXT
        case .previousTrack: keyCode = 18   // NX_KEYTYPE_PREVIOUS
        }

        func postKey(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyCode << 16) | ((down ? 0xa : 0xb) << 8))
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )
            event?.cgEvent?.post(tap: .cgSessionEventTap)
        }

        postKey(down: true)
        postKey(down: false)
        return true
    }

    private func sendMediaRemoteCommand(_ command: MediaCommand) -> Bool {
        typealias SendCommandFn = @convention(c) (UInt32, CFDictionary?) -> Bool
        let frameworkURL = NSURL(fileURLWithPath: "/System/Library/PrivateFrameworks/MediaRemote.framework")
        guard let bundle = CFBundleCreate(kCFAllocatorDefault, frameworkURL),
              let ptr = CFBundleGetFunctionPointerForName(bundle, "MRMediaRemoteSendCommand" as CFString)
        else {
            return false
        }

        let sendFn = unsafeBitCast(ptr, to: SendCommandFn.self)
        // MRMediaRemoteCommand constants: TogglePlayPause = 2, NextTrack = 4, PreviousTrack = 5.
        let mrCommand: UInt32
        switch command {
        case .togglePlayPause: mrCommand = 2
        case .nextTrack: mrCommand = 4
        case .previousTrack: mrCommand = 5
        }
        return sendFn(mrCommand, nil)
    }
}
