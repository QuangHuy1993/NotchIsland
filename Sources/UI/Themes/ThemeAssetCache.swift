import AppKit
import Foundation
import Lottie

/// Lazily loads and caches vector PDF images and Lottie animations for only the active theme,
/// purging all previous theme assets immediately when switching themes.
@MainActor
final class ThemeAssetCache {
    // MARK: - Properties

    private(set) var loadedThemeID: String?
    private var images: [String: NSImage] = [:]
    private var lottieAnimations: [String: LottieAnimation] = [:]
    private let overrideThemesRoot: URL?

    /// Total number of cached images + Lottie compositions currently resident in RAM.
    var cachedAssetCount: Int {
        images.count + lottieAnimations.count
    }

    // MARK: - Lifecycle

    init(themesRootURL: URL? = nil) {
        self.overrideThemesRoot = themesRootURL
    }

    // MARK: - Public Methods

    /// Ensures only `theme`'s assets are loaded in memory; unloads previous theme assets first.
    func prepareAssets(for theme: any NotchTheme) {
        if loadedThemeID != theme.id {
            unloadAll()
            loadedThemeID = theme.id
        }

        if let left = theme.leftCompactAsset, images[left] == nil {
            if let image = loadVectorPDF(named: left, themeID: theme.id) {
                images[left] = image
            }
        }
        if let right = theme.rightCompactAsset, images[right] == nil {
            if let image = loadVectorPDF(named: right, themeID: theme.id) {
                images[right] = image
            }
        }
        if let bottomLeft = theme.bottomLeftExpandedAsset, images[bottomLeft] == nil {
            if let image = loadVectorPDF(named: bottomLeft, themeID: theme.id) {
                images[bottomLeft] = image
            }
        }
        if let bottomRight = theme.bottomRightExpandedAsset, images[bottomRight] == nil {
            if let image = loadVectorPDF(named: bottomRight, themeID: theme.id) {
                images[bottomRight] = image
            }
        }
        if let lottie = theme.expandedLottieAsset, lottieAnimations[lottie] == nil {
            if let anim = loadLottieAnimation(named: lottie, themeID: theme.id) {
                lottieAnimations[lottie] = anim
            }
        }
    }

    /// Releases all cached theme images and Lottie compositions from memory.
    func unloadAll() {
        images.removeAll()
        lottieAnimations.removeAll()
        loadedThemeID = nil
    }

    func image(named name: String?) -> NSImage? {
        guard let name else { return nil }
        return images[name]
    }

    func lottieAnimation(named name: String?) -> LottieAnimation? {
        guard let name else { return nil }
        return lottieAnimations[name]
    }

    // MARK: - Private Loaders

    private func loadVectorPDF(named filename: String, themeID: String) -> NSImage? {
        guard let url = resolveAssetURL(filename: filename, themeID: themeID) else {
            AppLogger.theme.warning("Missing theme vector asset: \(themeID)/\(filename)")
            return nil
        }
        return NSImage(contentsOf: url)
    }

    private func loadLottieAnimation(named filename: String, themeID: String) -> LottieAnimation? {
        guard let url = resolveAssetURL(filename: filename, themeID: themeID) else {
            AppLogger.theme.warning("Missing theme Lottie asset: \(themeID)/\(filename)")
            return nil
        }
        return LottieAnimation.filepath(url.path)
    }

    private func resolveAssetURL(filename: String, themeID: String) -> URL? {
        let candidateRoots: [URL] = [
            overrideThemesRoot,
            Bundle.main.resourceURL?.appendingPathComponent("Themes"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Themes"),
            URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent() // Themes/
                .deletingLastPathComponent() // UI/
                .deletingLastPathComponent() // Sources/
                .deletingLastPathComponent() // NotchIsland/
                .appendingPathComponent("Resources/Themes")
        ].compactMap { $0 }

        for root in candidateRoots {
            let fileURL = root.appendingPathComponent(themeID).appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                return fileURL
            }
        }
        return nil
    }
}
