import AppKit
import Foundation
import Observation

/// Parsed GitHub Release metadata.
struct GitHubRelease: Sendable, Equatable {
    struct Asset: Decodable, Sendable, Equatable {
        let name: String
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let version: String
    let title: String
    let notes: String
    let htmlURL: URL
    let zipAssetURL: URL?
    let dmgAssetURL: URL?
}

/// Pure SemVer parser and comparator (handles `v` prefix and multi-digit segments like `1.10.0 > 1.2.0`).
enum SemVerComparator {
    static func normalize(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("v") {
            trimmed.removeFirst()
        }
        if let dashIndex = trimmed.firstIndex(of: "-") {
            trimmed = String(trimmed[..<dashIndex])
        }
        return trimmed
    }

    static func parseComponents(_ raw: String) -> [Int]? {
        let normalized = normalize(raw)
        guard !normalized.isEmpty else { return nil }
        let parts = normalized.split(separator: ".")
        guard !parts.isEmpty else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard let value = Int(part), value >= 0 else { return nil }
            numbers.append(value)
        }
        return numbers
    }

    /// Returns `true` when `remote` is strictly newer than `current`.
    static func isNewer(remote: String, than current: String) -> Bool {
        guard let rParts = parseComponents(remote), let cParts = parseComponents(current) else {
            return false
        }
        let maxCount = max(rParts.count, cParts.count)
        for idx in 0..<maxCount {
            let r = idx < rParts.count ? rParts[idx] : 0
            let c = idx < cParts.count ? cParts[idx] : 0
            if r != c {
                return r > c
            }
        }
        return false
    }
}

/// Abstraction over GitHub Releases API fetching for deterministic unit testing.
protocol ReleaseFetching: Sendable {
    func fetchLatestRelease(repoSlug: String) async throws -> GitHubRelease?
}

/// Production GitHub Releases API client.
struct URLSessionReleaseFetcher: ReleaseFetching {
    private struct APIReply: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: URL
        let draft: Bool?
        let prerelease: Bool?
        let assets: [GitHubRelease.Asset]
    }

    func fetchLatestRelease(repoSlug: String) async throws -> GitHubRelease? {
        let cleanedSlug = repoSlug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedSlug.isEmpty,
              let url = URL(string: "https://api.github.com/repos/\(cleanedSlug)/releases/latest")
        else {
            return nil
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NotchIsland-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 404 {
            // Repository has no published releases yet.
            return nil
        }
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "GitHubReleaseUpdater", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "GitHub API HTTP \(http.statusCode)"
            ])
        }

        let reply = try JSONDecoder().decode(APIReply.self, from: data)
        guard reply.draft != true else { return nil }

        let zipAsset = reply.assets.first { $0.name.lowercased().hasSuffix(".zip") }
        let dmgAsset = reply.assets.first { $0.name.lowercased().hasSuffix(".dmg") }

        return GitHubRelease(
            tagName: reply.tag_name,
            version: SemVerComparator.normalize(reply.tag_name),
            title: reply.name ?? reply.tag_name,
            notes: reply.body ?? "",
            htmlURL: reply.html_url,
            zipAssetURL: zipAsset?.browserDownloadURL,
            dmgAssetURL: dmgAsset?.browserDownloadURL
        )
    }
}

/// Checks GitHub Releases periodically and supports 1-click `.zip` self-update & relaunch.
@MainActor
@Observable
final class GitHubReleaseUpdater {
    // MARK: - Properties

    var repoSlug: String {
        didSet { userDefaults.set(repoSlug, forKey: DefaultsKey.repoSlug) }
    }

    var autoCheckEnabled: Bool {
        didSet { userDefaults.set(autoCheckEnabled, forKey: DefaultsKey.autoCheck) }
    }

    let currentVersion: String
    private(set) var availableRelease: GitHubRelease?
    private(set) var isChecking = false
    private(set) var isInstalling = false
    private(set) var lastCheckedAt: Date?
    private(set) var statusMessage: String?

    private let fetcher: ReleaseFetching
    private let userDefaults: UserDefaults
    @ObservationIgnored private let taskBox = TaskBox()

    private enum DefaultsKey {
        static let repoSlug = "notchisland.updater.repoSlug"
        static let autoCheck = "notchisland.updater.autoCheck"
    }

    private final class TaskBox: @unchecked Sendable {
        var scheduleTask: Task<Void, Never>?
    }

    // MARK: - Lifecycle

    init(
        currentVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
        defaultRepoSlug: String = "QuangHuy1993/NotchIsland",
        fetcher: ReleaseFetching = URLSessionReleaseFetcher(),
        userDefaults: UserDefaults = .standard
    ) {
        self.currentVersion = currentVersion
        self.fetcher = fetcher
        self.userDefaults = userDefaults
        self.repoSlug = userDefaults.string(forKey: DefaultsKey.repoSlug) ?? defaultRepoSlug
        if userDefaults.object(forKey: DefaultsKey.autoCheck) == nil {
            self.autoCheckEnabled = true
        } else {
            self.autoCheckEnabled = userDefaults.bool(forKey: DefaultsKey.autoCheck)
        }
    }

    deinit {
        taskBox.scheduleTask?.cancel()
    }

    // MARK: - Public Methods

    /// Starts delayed initial update check (5s after launch) and 6-hour periodic checks.
    func start() {
        guard autoCheckEnabled else { return }
        taskBox.scheduleTask?.cancel()
        taskBox.scheduleTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(5))
                while !Task.isCancelled {
                    guard let self, self.autoCheckEnabled else { return }
                    await self.checkForUpdates(userInitiated: false)
                    try await Task.sleep(for: .seconds(6 * 3600))
                }
            } catch {
                return
            }
        }
    }

    func teardown() {
        taskBox.scheduleTask?.cancel()
        taskBox.scheduleTask = nil
    }

    /// Queries GitHub Releases for a newer version than `currentVersion`.
    func checkForUpdates(userInitiated: Bool = true) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        do {
            let release = try await fetcher.fetchLatestRelease(repoSlug: repoSlug)
            lastCheckedAt = .now

            if let release, SemVerComparator.isNewer(remote: release.version, than: currentVersion) {
                availableRelease = release
                statusMessage = "Có bản mới v\(release.version)"
                AppLogger.app.info("Update available: v\(release.version) (current v\(self.currentVersion))")
            } else {
                availableRelease = nil
                if userInitiated {
                    statusMessage = "Đang ở bản mới nhất (v\(currentVersion))"
                } else {
                    statusMessage = nil
                }
            }
        } catch {
            if userInitiated {
                statusMessage = "Không kiểm tra được: \(error.localizedDescription)"
            }
            AppLogger.app.warning("Update check failed: \(error.localizedDescription)")
        }
    }

    /// Downloads the `.zip` asset and swaps the running `.app` bundle, or opens the release page as fallback.
    func installAvailableUpdate() async {
        guard let release = availableRelease, !isInstalling else { return }

        guard let zipURL = release.zipAssetURL,
              Bundle.main.bundleURL.pathExtension == "app"
        else {
            NSWorkspace.shared.open(release.dmgAssetURL ?? release.htmlURL)
            return
        }

        isInstalling = true
        statusMessage = "Đang tải v\(release.version)..."
        defer { isInstalling = false }

        do {
            let (downloadedURL, response) = try await URLSession.shared.download(from: zipURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                statusMessage = "Tải bản cập nhật thất bại"
                return
            }

            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("NotchIslandUpdate-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

            let zipCopy = tempDir.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: downloadedURL, to: zipCopy)

            let unzipDir = tempDir.appendingPathComponent("extracted", isDirectory: true)
            try FileManager.default.createDirectory(at: unzipDir, withIntermediateDirectories: true)

            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-xk", zipCopy.path, unzipDir.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else {
                statusMessage = "Giải nén bản cập nhật thất bại"
                return
            }

            let contents = try FileManager.default.contentsOfDirectory(at: unzipDir, includingPropertiesForKeys: nil)
            guard let newAppURL = contents.first(where: { $0.pathExtension == "app" }) else {
                NSWorkspace.shared.open(release.htmlURL)
                return
            }

            let currentAppURL = Bundle.main.bundleURL
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = """
            while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
            rm -rf "\(currentAppURL.path)"
            mv "\(newAppURL.path)" "\(currentAppURL.path)"
            open "\(currentAppURL.path)"
            rm -rf "\(tempDir.path)"
            """

            let launcher = Process()
            launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
            launcher.arguments = ["-c", script]
            try launcher.run()

            NSApp.terminate(nil)
        } catch {
            statusMessage = "Lỗi cập nhật: \(error.localizedDescription)"
            AppLogger.app.error("Update install failed: \(error.localizedDescription)")
        }
    }
}
