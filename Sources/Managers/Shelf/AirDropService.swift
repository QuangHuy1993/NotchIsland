import AppKit
import Foundation

/// Dispatches files directly to macOS native AirDrop via `NSSharingService`.
@MainActor
enum AirDropService {
    /// Sends the provided local file URLs via AirDrop.
    /// - Returns: `true` if AirDrop accepted the items.
    @discardableResult
    static func send(urls: [URL]) -> Bool {
        guard !urls.isEmpty,
              let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: urls)
        else {
            AppLogger.shelf.warning("AirDrop service unavailable for \(urls.count) item(s)")
            return false
        }

        service.perform(withItems: urls)
        AppLogger.shelf.info("Dispatched \(urls.count) file(s) to AirDrop")
        return true
    }
}
