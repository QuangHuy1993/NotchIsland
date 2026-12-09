import AppKit
import Foundation
import Observation

/// Abstraction for playing an alarm chime when Pomodoro completes (mockable in tests).
@MainActor
protocol PomodoroAlarmPlaying: AnyObject {
    func playCompletionChime()
}

/// Plays a gentle native macOS chime (`Glass`) twice when the timer finishes.
@MainActor
final class SystemPomodoroAlarmPlayer: PomodoroAlarmPlaying {
    func playCompletionChime() {
        if let sound = NSSound(named: NSSound.Name("Glass")) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }
}

/// Pomodoro / countdown timer that tracks remaining time via `targetEndDate`
/// so sleep/wake cycles never introduce clock drift.
@MainActor
@Observable
final class PomodoroManager {
    enum TimerState: String, Sendable, Equatable {
        case idle
        case running
        case paused
        case completed
    }

    // MARK: - Properties

    private(set) var state: TimerState = .idle
    private(set) var targetEndDate: Date?
    private(set) var pausedRemaining: TimeInterval = 25 * 60
    private(set) var totalDuration: TimeInterval = 25 * 60
    private(set) var displayRemaining: TimeInterval = 25 * 60

    var isEnabled: Bool {
        didSet {
            userDefaults.set(isEnabled, forKey: DefaultsKey.enabled)
            if !isEnabled { reset() }
        }
    }

    var isSoundEnabled: Bool {
        didSet {
            userDefaults.set(isSoundEnabled, forKey: DefaultsKey.soundEnabled)
        }
    }

    private let userDefaults: UserDefaults
    private let alarmPlayer: PomodoroAlarmPlaying
    @ObservationIgnored private let taskBox = TaskBox()

    private enum DefaultsKey {
        static let enabled = "notchisland.pomodoro.enabled"
        static let soundEnabled = "notchisland.pomodoro.soundEnabled"
    }

    private final class TaskBox: @unchecked Sendable {
        var ticker: Task<Void, Never>?
    }

    // MARK: - Lifecycle

    init(
        userDefaults: UserDefaults = .standard,
        alarmPlayer: PomodoroAlarmPlaying = SystemPomodoroAlarmPlayer()
    ) {
        self.userDefaults = userDefaults
        self.alarmPlayer = alarmPlayer
        if userDefaults.object(forKey: DefaultsKey.enabled) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = userDefaults.bool(forKey: DefaultsKey.enabled)
        }
        if userDefaults.object(forKey: DefaultsKey.soundEnabled) == nil {
            self.isSoundEnabled = true
        } else {
            self.isSoundEnabled = userDefaults.bool(forKey: DefaultsKey.soundEnabled)
        }
    }

    deinit {
        taskBox.ticker?.cancel()
    }

    // MARK: - Public Methods

    /// Starts a new countdown for `minutes` minutes from `now`.
    func start(minutes: Int, now: Date = .now) {
        guard isEnabled else { return }
        let seconds = TimeInterval(max(1, minutes) * 60)
        totalDuration = seconds
        targetEndDate = now.addingTimeInterval(seconds)
        pausedRemaining = seconds
        displayRemaining = seconds
        state = .running
        startTicker()
    }

    /// Pauses the running timer, preserving remaining seconds.
    func pause(now: Date = .now) {
        guard state == .running else { return }
        let remaining = remainingSeconds(at: now)
        pausedRemaining = remaining
        displayRemaining = remaining
        targetEndDate = nil
        state = .paused
        taskBox.ticker?.cancel()
        taskBox.ticker = nil
    }

    /// Resumes a paused timer from `pausedRemaining`.
    func resume(now: Date = .now) {
        guard isEnabled, state == .paused, pausedRemaining > 0 else { return }
        targetEndDate = now.addingTimeInterval(pausedRemaining)
        state = .running
        startTicker()
    }

    /// Resets the timer back to idle.
    func reset() {
        taskBox.ticker?.cancel()
        taskBox.ticker = nil
        targetEndDate = nil
        state = .idle
        pausedRemaining = totalDuration
        displayRemaining = totalDuration
    }

    /// Computes exact remaining seconds relative to `now` (pure & sleep-safe).
    func remainingSeconds(at now: Date = .now) -> TimeInterval {
        switch state {
        case .idle:
            return totalDuration
        case .paused:
            return max(0, pausedRemaining)
        case .completed:
            return 0
        case .running:
            guard let targetEndDate else { return 0 }
            return max(0, targetEndDate.timeIntervalSince(now))
        }
    }

    /// Formats `remainingSeconds(at:)` as `MM:SS`.
    func formattedRemaining(at now: Date = .now) -> String {
        let total = Int(ceil(remainingSeconds(at: now)))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    /// Refreshes `displayRemaining` and transitions to `.completed` when reaching 0.
    func sync(now: Date = .now) {
        guard state == .running else { return }
        let remaining = remainingSeconds(at: now)
        displayRemaining = remaining
        if remaining <= 0 {
            state = .completed
            targetEndDate = nil
            taskBox.ticker?.cancel()
            taskBox.ticker = nil
            if isSoundEnabled {
                alarmPlayer.playCompletionChime()
            }
        }
    }

    // MARK: - Private Ticker

    private func startTicker() {
        taskBox.ticker?.cancel()
        taskBox.ticker = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self else { return }
                    self.sync()
                    if self.state != .running { return }
                } catch {
                    return
                }
            }
        }
    }
}
