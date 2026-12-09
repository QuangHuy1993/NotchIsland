import AppKit
import Foundation

/// Bounded in-memory cache for track artwork images keyed by URL string.
@MainActor
final class ArtworkCache {
    // MARK: - Properties

    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 20
        return cache
    }()

    private var inFlightURLs: Set<URL> = []

    // MARK: - Public Methods

    /// Returns a cached `NSImage` synchronously if available.
    func cachedImage(for url: URL) -> NSImage? {
        cache.object(forKey: url.absoluteString as NSString)
    }

    /// Fetches and caches an image from `url`, returning `nil` if the download fails or is already in flight.
    func loadImage(from url: URL) async -> NSImage? {
        if let existing = cachedImage(for: url) {
            return existing
        }
        guard !inFlightURLs.contains(url) else { return nil }
        inFlightURLs.insert(url)
        defer { inFlightURLs.remove(url) }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let image = NSImage(data: data)
            else {
                return nil
            }
            cache.setObject(image, forKey: url.absoluteString as NSString)
            return image
        } catch {
            return nil
        }
    }
}
