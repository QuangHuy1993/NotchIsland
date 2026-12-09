import EventKit
import Foundation
import Testing
@testable import NotchIsland

private final class MockEventStoreBackend: EventStoreBackend, @unchecked Sendable {
    var status: EKAuthorizationStatus
    var grantOnRequest = true
    var events: [CalendarEventItem] = []

    var authorizationStatus: EKAuthorizationStatus { status }

    init(status: EKAuthorizationStatus = .notDetermined) {
        self.status = status
    }

    func requestFullAccess() async -> Bool {
        if grantOnRequest {
            status = .fullAccess
            return true
        }
        status = .denied
        return false
    }

    func fetchUpcomingEvents(from startDate: Date, hoursAhead: Int) -> [CalendarEventItem] {
        guard status == .fullAccess else { return [] }
        return events.sorted { $0.startDate < $1.startDate }
    }
}

@Suite("Phase 3 — Vietnamese Lunar Calendar & EventKit")
struct Phase3Tests {
    // MARK: - Vietnamese Lunar Calendar Accuracy (GMT+7)

    @Test("Converts known Tet Nguyen Dan, Mid-Autumn, and Leap Month dates accurately")
    func knownVietnameseLunarDates() {
        // Mùng 1 Tết Giáp Thìn: 10/02/2024
        let tet2024 = LunarCalendarEngine.convertSolarToLunar(day: 10, month: 2, year: 2024)
        #expect(tet2024.day == 1)
        #expect(tet2024.month == 1)
        #expect(tet2024.year == 2024)
        #expect(tet2024.isLeapMonth == false)
        #expect(tet2024.canChiYear == "Giáp Thìn")
        #expect(tet2024.holidayName == "Mùng 1 Tết")
        #expect(tet2024.isSpecialMoonDay == true)

        // Mùng 1 Tết Ất Tỵ: 29/01/2025
        let tet2025 = LunarCalendarEngine.convertSolarToLunar(day: 29, month: 1, year: 2025)
        #expect(tet2025.day == 1)
        #expect(tet2025.month == 1)
        #expect(tet2025.year == 2025)
        #expect(tet2025.canChiYear == "Ất Tỵ")

        // Mùng 1 Tết Bính Ngọ: 17/02/2026
        let tet2026 = LunarCalendarEngine.convertSolarToLunar(day: 17, month: 2, year: 2026)
        #expect(tet2026.day == 1)
        #expect(tet2026.month == 1)
        #expect(tet2026.year == 2026)
        #expect(tet2026.canChiYear == "Bính Ngọ")

        // Tết Trung Thu 2024: 17/09/2024 -> 15/08/2024 ÂL
        let midAutumn2024 = LunarCalendarEngine.convertSolarToLunar(day: 17, month: 9, year: 2024)
        #expect(midAutumn2024.day == 15)
        #expect(midAutumn2024.month == 8)
        #expect(midAutumn2024.holidayName == "Tết Trung Thu")

        // Tháng 6 Nhuận năm Ất Tỵ: 25/07/2025 -> 01/06N/2025 ÂL
        let leapMonth2025 = LunarCalendarEngine.convertSolarToLunar(day: 25, month: 7, year: 2025)
        #expect(leapMonth2025.day == 1)
        #expect(leapMonth2025.month == 6)
        #expect(leapMonth2025.isLeapMonth == true)
        #expect(leapMonth2025.shortDisplay == "01/06N")
        #expect(leapMonth2025.holidayName == nil)
    }

    @Test("Evaluates Date in Asia/Ho_Chi_Minh timezone across UTC midnight boundary")
    func vietnamTimezoneMidnightBoundary() throws {
        // 2026-02-16 17:30:00 UTC == 2026-02-17 00:30:00 GMT+7 (already Mùng 1 Tết Bính Ngọ in VN)
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let instant = try #require(
            utcCalendar.date(from: DateComponents(year: 2026, month: 2, day: 16, hour: 17, minute: 30))
        )

        let lunar = LunarCalendarEngine.lunarDate(for: instant)
        #expect(lunar.day == 1)
        #expect(lunar.month == 1)
        #expect(lunar.year == 2026)
        #expect(lunar.canChiYear == "Bính Ngọ")
    }

    // MARK: - CalendarManager & EventKit Edge Cases

    @Test("CalendarManager handles denied and granted EventKit access safely")
    @MainActor
    func eventKitAuthorizationAndEvents() async {
        let backend = MockEventStoreBackend(status: .notDetermined)
        let sampleEvent = CalendarEventItem(
            id: "evt-1",
            title: "Daily Standup",
            startDate: Date(timeIntervalSince1970: 1_700_000_000),
            endDate: Date(timeIntervalSince1970: 1_700_001_800),
            isAllDay: false,
            location: nil
        )
        let allDayEvent = CalendarEventItem(
            id: "evt-2",
            title: "Company Retreat",
            startDate: Date(timeIntervalSince1970: 1_700_000_000),
            endDate: Date(timeIntervalSince1970: 1_700_086_400),
            isAllDay: true,
            location: nil
        )
        backend.events = [sampleEvent, allDayEvent]

        let manager = CalendarManager(backend: backend)
        manager.refreshEvents()
        #expect(manager.upcomingEvents.isEmpty)

        // Denied access keeps events empty without crashing.
        backend.grantOnRequest = false
        await manager.requestCalendarAccess()
        #expect(manager.authorizationStatus == .denied)
        #expect(manager.upcomingEvents.isEmpty)

        // Granted access immediately loads upcoming events.
        backend.grantOnRequest = true
        await manager.requestCalendarAccess()
        #expect(manager.authorizationStatus == .fullAccess)
        #expect(manager.upcomingEvents.count == 2)
        #expect(allDayEvent.formattedTime() == "Cả ngày")
        #expect(sampleEvent.formattedTime().count == 5)
    }
}
