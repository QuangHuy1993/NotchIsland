import Foundation

/// Cancelable Task-based debouncer used for hover hysteresis on `@MainActor`.
@MainActor
final class HoverDebouncer {
    // MARK: - Properties

    nonisolated(unsafe) private var pendingTask: Task<Void, Never>?

    // MARK: - Lifecycle

    deinit {
        pendingTask?.cancel()
    }

    // MARK: - Public Methods

    /// Cancels any previous pending work and schedules `action` after `delay`.
    /// - Parameters:
    ///   - delay: Minimum duration to wait before executing `action`.
    ///   - action: Closure executed on `@MainActor` if not canceled before `delay` elapses.
    func schedule(delay: Duration, action: @escaping @MainActor () -> Void) {
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
                guard !Task.isCancelled, self != nil else { return }
                action()
            } catch {
                // Cancellation is expected when hover state changes rapidly.
            }
        }
    }

    /// Cancels any currently scheduled action.
    func cancel() {
        pendingTask?.cancel()
        pendingTask = nil
    }
}
