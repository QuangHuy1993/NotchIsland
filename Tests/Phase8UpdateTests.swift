import Foundation
import Testing
@testable import NotchIsland

private final class MockReleaseFetcher: ReleaseFetching, @unchecked Sendable {
    var result: Result<GitHubRelease?, Error> = .success(nil)

    func fetchLatestRelease(repoSlug: String) async throws -> GitHubRelease? {
        try result.get()
    }
}

@Suite("Phase 8 — GitHub Releases Auto-Updater")
struct Phase8UpdateTests {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "com.quanghuy.NotchIsland.updater.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    @Test("SemVerComparator handles v-prefix, multi-digit components, and pre-release tags")
    func semVerComparison() {
        #expect(SemVerComparator.isNewer(remote: "v0.2.0", than: "0.1.0") == true)
        #expect(SemVerComparator.isNewer(remote: "1.10.0", than: "1.2.0") == true)
        #expect(SemVerComparator.isNewer(remote: "v1.0.1", than: "1.0.0") == true)
        #expect(SemVerComparator.isNewer(remote: "v0.1.0", than: "0.1.0") == false)
        #expect(SemVerComparator.isNewer(remote: "0.0.9", than: "0.1.0") == false)
        #expect(SemVerComparator.isNewer(remote: "v0.2.0-beta.1", than: "0.1.0") == true)
        #expect(SemVerComparator.isNewer(remote: "invalid", than: "0.1.0") == false)
    }

    @Test("GitHubReleaseUpdater detects newer release, ignores same version, and handles errors")
    @MainActor
    func updaterLifecycleAndErrors() async {
        let fetcher = MockReleaseFetcher()
        let updater = GitHubReleaseUpdater(
            currentVersion: "0.1.0",
            defaultRepoSlug: "QuangHuy1993/NotchIsland",
            fetcher: fetcher,
            userDefaults: makeIsolatedDefaults()
        )

        // Newer release detected.
        let newer = GitHubRelease(
            tagName: "v0.2.0",
            version: "0.2.0",
            title: "NotchIsland v0.2.0",
            notes: "Theme Noel & Tết",
            htmlURL: URL(string: "https://github.com/QuangHuy1993/NotchIsland/releases/tag/v0.2.0")!,
            zipAssetURL: URL(string: "https://github.com/QuangHuy1993/NotchIsland/releases/download/v0.2.0/NotchIsland-v0.2.0-arm64.zip")!,
            dmgAssetURL: nil
        )
        fetcher.result = .success(newer)
        await updater.checkForUpdates(userInitiated: true)
        #expect(updater.availableRelease?.version == "0.2.0")
        #expect(updater.statusMessage?.contains("0.2.0") == true)

        // Same version -> no update available.
        let same = GitHubRelease(
            tagName: "v0.1.0",
            version: "0.1.0",
            title: "v0.1.0",
            notes: "",
            htmlURL: URL(string: "https://github.com/QuangHuy1993/NotchIsland/releases/tag/v0.1.0")!,
            zipAssetURL: nil,
            dmgAssetURL: nil
        )
        fetcher.result = .success(same)
        await updater.checkForUpdates(userInitiated: true)
        #expect(updater.availableRelease == nil)

        // Network error handled gracefully.
        fetcher.result = .failure(NSError(domain: "Net", code: -1009, userInfo: [NSLocalizedDescriptionKey: "Offline"]))
        await updater.checkForUpdates(userInitiated: true)
        #expect(updater.statusMessage?.contains("Offline") == true)
    }
}
