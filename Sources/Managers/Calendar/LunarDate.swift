import Foundation

/// Represents a Vietnamese Lunar Calendar date (GMT+7) with Can Chi metadata and notable holidays.
struct LunarDate: Sendable, Equatable {
    let day: Int
    let month: Int
    let year: Int
    let isLeapMonth: Bool
    let julianDay: Int
    let canChiDay: String
    let canChiMonth: String
    let canChiYear: String

    /// Whether the date falls on Mùng 1 (New Moon) or Rằm (Full Moon).
    var isSpecialMoonDay: Bool {
        day == 1 || day == 15
    }

    /// Compact representation suitable for the collapsed notch ear (e.g., `01/11 ÂL` or `01/06N`).
    var shortDisplay: String {
        let dayStr = String(format: "%02d", day)
        let monthStr = String(format: "%02d", month)
        return isLeapMonth ? "\(dayStr)/\(monthStr)N" : "\(dayStr)/\(monthStr) ÂL"
    }

    /// Full readable Vietnamese lunar string.
    var fullDisplay: String {
        let dayPrefix = day <= 10 ? "Mùng \(day)" : "\(day)"
        let leapSuffix = isLeapMonth ? " (Nhuận)" : ""
        return "\(dayPrefix) tháng \(month)\(leapSuffix) · \(canChiYear)"
    }

    /// Major traditional Vietnamese lunar holidays if applicable.
    var holidayName: String? {
        guard !isLeapMonth else { return nil }
        switch (month, day) {
        case (1, 1): return "Mùng 1 Tết"
        case (1, 2): return "Mùng 2 Tết"
        case (1, 3): return "Mùng 3 Tết"
        case (1, 15): return "Rằm tháng Giêng"
        case (3, 10): return "Giỗ Tổ Hùng Vương"
        case (4, 15): return "Lễ Phật Đản"
        case (5, 5): return "Tết Đoan Ngọ"
        case (7, 15): return "Lễ Vu Lan"
        case (8, 15): return "Tết Trung Thu"
        case (12, 23): return "Ông Công Ông Táo"
        default: return nil
        }
    }
}
