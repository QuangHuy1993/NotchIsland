import EventKit
import SwiftUI

/// Displays Vietnamese Solar + Lunar dates, current weather, and upcoming EventKit events (hidden when empty).
struct CalendarTabView: View {
    // MARK: - Properties

    let calendarManager: CalendarManager
    let weatherManager: WeatherManager?
    var palette: NotchThemePalette = DefaultTheme().palette

    private static let solarFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "EEEE, dd/MM/yyyy"
        return formatter
    }()

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            headerRow
            eventRowIfPresent
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Subviews

    private var headerRow: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text(Self.solarFormatter.string(from: calendarManager.currentDate).capitalized)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.primaryTextColor)

                    if let holiday = calendarManager.currentLunarDate.holidayName {
                        badge(text: holiday, tint: palette.secondaryAccent)
                    } else if calendarManager.currentLunarDate.isSpecialMoonDay {
                        badge(
                            text: calendarManager.currentLunarDate.day == 1 ? "Mùng 1" : "Rằm",
                            tint: palette.accentColor
                        )
                    }
                }

                Text(calendarManager.currentLunarDate.fullDisplay)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondaryTextColor)
            }

            Spacer()

            if let weather = weatherManager?.currentWeather {
                HStack(spacing: 4) {
                    Image(systemName: weather.symbolName)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.accentColor)
                    Text("\(weather.temperatureCelsius)°C · \(weather.conditionText)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.primaryTextColor.opacity(0.9))
                }
            }
        }
    }

    /// Only renders an event row when an actual upcoming event exists or Calendar access hasn't been requested yet.
    @ViewBuilder
    private var eventRowIfPresent: some View {
        if calendarManager.authorizationStatus == .fullAccess {
            if let next = calendarManager.upcomingEvents.first {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text(next.formattedTime())
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.primaryTextColor.opacity(0.85))
                    Text(next.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.secondaryTextColor)
                        .lineLimit(1)
                }
            }
        } else if calendarManager.authorizationStatus == .notDetermined {
            Button {
                Task {
                    await calendarManager.requestCalendarAccess()
                }
            } label: {
                Label("Kết nối Apple Calendar", systemImage: "calendar.badge.plus")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.accentColor)
            }
            .buttonStyle(.plain)
        }
    }

    private func badge(text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.18), in: Capsule())
    }
}
