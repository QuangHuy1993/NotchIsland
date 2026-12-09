import Foundation

/// Lightweight representation of an Apple Calendar event for Notch display.
struct CalendarEventItem: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let location: String?

    /// Returns a compact time label (e.g., `14:00` or `Cả ngày`).
    func formattedTime(locale: Locale = Locale(identifier: "vi_VN")) -> String {
        if isAllDay {
            return "Cả ngày"
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: startDate)
    }
}
