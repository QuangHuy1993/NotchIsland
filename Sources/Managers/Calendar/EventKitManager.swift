import EventKit
import Foundation
import Observation

/// Abstraction over `EKEventStore` so `CalendarManager` can be unit-tested without triggering TCC prompts.
protocol EventStoreBackend: Sendable {
    var authorizationStatus: EKAuthorizationStatus { get }
    func requestFullAccess() async -> Bool
    func fetchUpcomingEvents(from startDate: Date, hoursAhead: Int) -> [CalendarEventItem]
}

/// Production backend backed by Apple `EventKit` (`EKEventStore`).
final class LiveEventStoreBackend: EventStoreBackend, @unchecked Sendable {
    // MARK: - Properties

    private let store = EKEventStore()

    var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    // MARK: - Public Methods

    func requestFullAccess() async -> Bool {
        do {
            return try await store.requestFullAccessToEvents()
        } catch {
            AppLogger.calendar.error("EventKit full access request failed: \(error.localizedDescription)")
            return false
        }
    }

    func fetchUpcomingEvents(from startDate: Date, hoursAhead: Int) -> [CalendarEventItem] {
        guard authorizationStatus == .fullAccess else { return [] }
        let endDate = Calendar.current.date(byAdding: .hour, value: max(1, hoursAhead), to: startDate) ?? startDate
        let predicate = store.predicateForEvents(withStart: startDate, end: endDate, calendars: nil)

        return store.events(matching: predicate)
            .filter { $0.endDate >= startDate }
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                CalendarEventItem(
                    id: event.eventIdentifier ?? UUID().uuidString,
                    title: event.title ?? "(Không có tiêu đề)",
                    startDate: event.startDate,
                    endDate: event.endDate,
                    isAllDay: event.isAllDay,
                    location: event.location
                )
            }
    }
}

/// Manages current clock, Vietnamese Lunar Calendar date, and upcoming Apple Calendar events.
@MainActor
@Observable
final class CalendarManager {
    // MARK: - Properties

    private let backend: EventStoreBackend
    private(set) var currentDate: Date
    private(set) var currentLunarDate: LunarDate
    private(set) var upcomingEvents: [CalendarEventItem] = []
    private(set) var authorizationStatus: EKAuthorizationStatus

    @ObservationIgnored private let observerToken = ObserverToken()

    private final class ObserverToken: @unchecked Sendable {
        var storeObserver: NSObjectProtocol?
        var dayObserver: NSObjectProtocol?
        var clockTask: Task<Void, Never>?

        func invalidate() {
            if let storeObserver {
                NotificationCenter.default.removeObserver(storeObserver)
                self.storeObserver = nil
            }
            if let dayObserver {
                NotificationCenter.default.removeObserver(dayObserver)
                self.dayObserver = nil
            }
            clockTask?.cancel()
            clockTask = nil
        }
    }

    // MARK: - Lifecycle

    init(backend: EventStoreBackend = LiveEventStoreBackend(), initialDate: Date = .now) {
        self.backend = backend
        self.currentDate = initialDate
        self.currentLunarDate = LunarCalendarEngine.lunarDate(for: initialDate)
        self.authorizationStatus = backend.authorizationStatus
    }

    deinit {
        observerToken.invalidate()
    }

    // MARK: - Public Methods

    /// Starts minute-aligned clock updates, observes calendar changes, and loads events if authorized.
    func start() {
        refreshClockAndLunar()
        refreshEvents()
        registerObservers()
        scheduleMinuteTick()
    }

    /// Stops all observers and background clock tasks.
    func teardown() {
        observerToken.invalidate()
    }

    /// Requests full Calendar access from the user and refreshes events if granted.
    func requestCalendarAccess() async {
        let granted = await backend.requestFullAccess()
        authorizationStatus = backend.authorizationStatus
        if granted {
            refreshEvents()
            AppLogger.calendar.info("Calendar full access granted")
        } else {
            AppLogger.calendar.warning("Calendar access denied or restricted")
        }
    }

    /// Refreshes the current solar date and Vietnamese lunar date.
    func refreshClockAndLunar(now: Date = .now) {
        currentDate = now
        currentLunarDate = LunarCalendarEngine.lunarDate(for: now)
    }

    /// Queries events within the next 24 hours from `referenceDate`.
    func refreshEvents(referenceDate: Date = .now) {
        authorizationStatus = backend.authorizationStatus
        guard authorizationStatus == .fullAccess else {
            upcomingEvents = []
            return
        }
        upcomingEvents = backend.fetchUpcomingEvents(from: referenceDate, hoursAhead: 24)
    }

    // MARK: - Private Helpers

    private func registerObservers() {
        if observerToken.storeObserver == nil {
            observerToken.storeObserver = NotificationCenter.default.addObserver(
                forName: .EKEventStoreChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshEvents()
                }
            }
        }

        if observerToken.dayObserver == nil {
            observerToken.dayObserver = NotificationCenter.default.addObserver(
                forName: .NSCalendarDayChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshClockAndLunar()
                    self?.refreshEvents()
                }
            }
        }
    }

    private func scheduleMinuteTick() {
        observerToken.clockTask?.cancel()
        observerToken.clockTask = Task { [weak self] in
            while !Task.isCancelled {
                let now = Date.now
                let seconds = Calendar.current.component(.second, from: now)
                let delaySeconds = max(1, 60 - seconds)
                do {
                    try await Task.sleep(for: .seconds(delaySeconds))
                    guard !Task.isCancelled, let self else { return }
                    self.refreshClockAndLunar()
                } catch {
                    return
                }
            }
        }
    }
}
