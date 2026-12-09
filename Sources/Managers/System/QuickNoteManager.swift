import Foundation
import Observation

/// Persists a lightweight 1-line quick note (Quick Scratchpad) in `UserDefaults`.
@MainActor
@Observable
final class QuickNoteManager {
    // MARK: - Properties

    var noteText: String {
        didSet {
            userDefaults.set(noteText, forKey: DefaultsKey.noteText)
        }
    }

    private let userDefaults: UserDefaults

    private enum DefaultsKey {
        static let noteText = "notchisland.utilities.quickNote"
    }

    // MARK: - Lifecycle

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.noteText = userDefaults.string(forKey: DefaultsKey.noteText) ?? ""
    }

    // MARK: - Public Methods

    /// Clears the saved quick note.
    func clear() {
        noteText = ""
    }
}
