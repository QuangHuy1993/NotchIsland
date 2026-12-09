import AppKit
import Foundation
import Observation

/// Manages temporary files dropped onto the Notch, persisting metadata and auto-cleaning expired files.
@MainActor
@Observable
final class FileShelfManager {
    // MARK: - Properties

    private(set) var items: [ShelfItem] = []
    var isEnabled: Bool {
        didSet { userDefaults.set(isEnabled, forKey: DefaultsKey.enabled) }
    }

    let storageDirectory: URL
    let retentionInterval: TimeInterval
    private let fileManager: FileManager
    private let userDefaults: UserDefaults

    private enum DefaultsKey {
        static let enabled = "notchisland.shelf.enabled"
        static let metadataFile = "shelf-index.json"
    }

    // MARK: - Lifecycle

    init(
        storageDirectory: URL? = nil,
        retentionInterval: TimeInterval = 24 * 3600,
        fileManager: FileManager = .default,
        userDefaults: UserDefaults = .standard
    ) {
        self.fileManager = fileManager
        self.userDefaults = userDefaults
        self.retentionInterval = max(60, retentionInterval)

        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.storageDirectory = appSupport
                .appendingPathComponent("NotchIsland", isDirectory: true)
                .appendingPathComponent("Shelf", isDirectory: true)
        }

        if userDefaults.object(forKey: DefaultsKey.enabled) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = userDefaults.bool(forKey: DefaultsKey.enabled)
        }
    }

    // MARK: - Public Methods

    /// Ensures the shelf directory exists, loads saved items, and purges expired files.
    func start(now: Date = .now) {
        ensureDirectoryExists()
        loadIndex()
        cleanupExpiredItems(now: now)
    }

    /// Copies dropped file URLs into the temporary shelf directory and records metadata.
    @discardableResult
    func addFiles(urls: [URL], now: Date = .now) -> [ShelfItem] {
        guard isEnabled else { return [] }
        ensureDirectoryExists()

        var added: [ShelfItem] = []
        for sourceURL in urls {
            guard sourceURL.isFileURL, fileManager.fileExists(atPath: sourceURL.path) else { continue }

            let id = UUID()
            let originalName = sourceURL.lastPathComponent
            let storedFileName = "\(id.uuidString)-\(originalName)"
            let destinationURL = storageDirectory.appendingPathComponent(storedFileName)

            do {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
                let attrs = try fileManager.attributesOfItem(atPath: destinationURL.path)
                let byteSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                let item = ShelfItem(
                    id: id,
                    originalName: originalName,
                    storedFileName: storedFileName,
                    byteSize: byteSize,
                    addedAt: now
                )
                items.insert(item, at: 0)
                added.append(item)
            } catch {
                AppLogger.shelf.error("Failed to copy dropped file '\(originalName)': \(error.localizedDescription)")
            }
        }

        if !added.isEmpty {
            saveIndex()
            AppLogger.shelf.info("Added \(added.count) item(s) to File Shelf")
        }
        return added
    }

    /// Returns the local file URL for a stored shelf item.
    func fileURL(for item: ShelfItem) -> URL {
        storageDirectory.appendingPathComponent(item.storedFileName)
    }

    /// Removes a single item and deletes its temporary copy from disk.
    func removeItem(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: index)
        try? fileManager.removeItem(at: fileURL(for: removed))
        saveIndex()
    }

    /// Removes all items and deletes all temporary files in the shelf.
    func clearAll() {
        for item in items {
            try? fileManager.removeItem(at: fileURL(for: item))
        }
        items.removeAll()
        saveIndex()
    }

    /// Deletes items older than `retentionInterval` relative to `now`.
    @discardableResult
    func cleanupExpiredItems(now: Date = .now) -> Int {
        let expired = items.filter { now.timeIntervalSince($0.addedAt) > retentionInterval }
        guard !expired.isEmpty else { return 0 }

        for item in expired {
            try? fileManager.removeItem(at: fileURL(for: item))
        }
        let expiredIDs = Set(expired.map(\.id))
        items.removeAll { expiredIDs.contains($0.id) }
        saveIndex()
        AppLogger.shelf.info("Cleaned up \(expired.count) expired shelf file(s)")
        return expired.count
    }

    // MARK: - Private Persistence

    private var indexURL: URL {
        storageDirectory.appendingPathComponent(DefaultsKey.metadataFile)
    }

    private func ensureDirectoryExists() {
        if !fileManager.fileExists(atPath: storageDirectory.path) {
            try? fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([ShelfItem].self, from: data)
        else {
            items = []
            return
        }
        items = decoded.filter { fileManager.fileExists(atPath: fileURL(for: $0).path) }
    }

    private func saveIndex() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}
