import Foundation
import Observation
import ServiceManagement

/// Abstraction over `SMAppService.mainApp` for deterministic unit testing.
protocol LaunchAtLoginBackend: Sendable {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

/// Production backend backed by `SMAppService.mainApp`.
struct SystemLaunchAtLoginBackend: LaunchAtLoginBackend {
    var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    func register() throws {
        try SMAppService.mainApp.register()
    }

    func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}

/// Manages Launch at Login registration via `SMAppService.mainApp`.
@MainActor
@Observable
final class LaunchAtLoginManager {
    // MARK: - Properties

    private let backend: LaunchAtLoginBackend
    private(set) var isEnabled: Bool
    private(set) var lastError: String?

    // MARK: - Lifecycle

    init(backend: LaunchAtLoginBackend = SystemLaunchAtLoginBackend()) {
        self.backend = backend
        self.isEnabled = backend.status == .enabled
    }

    // MARK: - Public Methods

    /// Synchronizes `isEnabled` with the current `SMAppService` status.
    func refresh() {
        isEnabled = backend.status == .enabled
    }

    /// Registers or unregisters the app as a macOS login item.
    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try backend.register()
            } else {
                try backend.unregister()
            }
            lastError = nil
            refresh()
            AppLogger.app.info("Launch at Login updated: enabled=\(self.isEnabled)")
            return true
        } catch {
            lastError = error.localizedDescription
            refresh()
            AppLogger.app.error("Launch at Login update failed: \(error.localizedDescription)")
            return false
        }
    }
}
