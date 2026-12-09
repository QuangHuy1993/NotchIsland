import Foundation

/// Represents a file temporarily stored in the Notch File Shelf.
struct ShelfItem: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    let originalName: String
    let storedFileName: String
    let byteSize: Int64
    let addedAt: Date

    /// Human-readable file size string (e.g., `1.2 MB`).
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: byteSize, countStyle: .file)
    }
}
