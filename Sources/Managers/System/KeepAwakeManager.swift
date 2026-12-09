import Foundation
import IOKit.pwr_mgt
import Observation

/// Abstraction over `IOPMAssertion` so `KeepAwakeManager` can be unit-tested safely.
protocol KeepAwakeAssertionBackend: Sendable {
    func createDisplayAssertion(reason: String) -> IOPMAssertionID?
    func releaseAssertion(id: IOPMAssertionID)
}

/// Production IOKit Power Management backend preventing idle display & system sleep.
struct SystemKeepAwakeBackend: KeepAwakeAssertionBackend {
    func createDisplayAssertion(reason: String) -> IOPMAssertionID? {
        var assertionID: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &assertionID
        )
        return result == kIOReturnSuccess ? assertionID : nil
    }

    func releaseAssertion(id: IOPMAssertionID) {
        IOPMAssertionRelease(id)
    }
}

/// Prevents the MacBook display from sleeping with 1-click (Caffeine / Keep Awake).
@MainActor
@Observable
final class KeepAwakeManager {
    // MARK: - Properties

    private(set) var isActive = false
    private let backend: KeepAwakeAssertionBackend
    @ObservationIgnored private let assertionBox = AssertionBox()

    private final class AssertionBox: @unchecked Sendable {
        var assertionID: IOPMAssertionID?
        var backend: KeepAwakeAssertionBackend?

        func releaseIfNeeded() {
            if let id = assertionID, let backend {
                backend.releaseAssertion(id: id)
                assertionID = nil
            }
        }
    }

    // MARK: - Lifecycle

    init(backend: KeepAwakeAssertionBackend = SystemKeepAwakeBackend()) {
        self.backend = backend
        self.assertionBox.backend = backend
    }

    deinit {
        assertionBox.releaseIfNeeded()
    }

    // MARK: - Public Methods

    /// Toggles Keep Awake on or off.
    func toggle() {
        if isActive {
            disable()
        } else {
            enable()
        }
    }

    /// Activates display sleep prevention.
    func enable() {
        guard !isActive else { return }
        if let id = backend.createDisplayAssertion(reason: "NotchIsland Keep Awake") {
            assertionBox.assertionID = id
            isActive = true
            AppLogger.app.info("Keep Awake enabled (assertion=\(id))")
        } else {
            AppLogger.app.error("Failed to create IOPMAssertion for Keep Awake")
        }
    }

    /// Releases the power assertion so macOS can sleep normally again.
    func disable() {
        guard isActive else { return }
        assertionBox.releaseIfNeeded()
        isActive = false
        AppLogger.app.info("Keep Awake disabled")
    }
}
