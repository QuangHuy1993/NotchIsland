import Foundation
import Observation

/// Lightweight weather snapshot for display alongside the Solar & Lunar calendar.
struct WeatherSnapshot: Sendable, Equatable {
    let temperatureCelsius: Int
    let conditionText: String
    let symbolName: String
}

/// Fetches current weather via Open-Meteo (zero API key) on a sparse 30-minute interval.
@MainActor
@Observable
final class WeatherManager {
    // MARK: - Properties

    private(set) var currentWeather: WeatherSnapshot?
    @ObservationIgnored private let taskBox = TaskBox()

    private final class TaskBox: @unchecked Sendable {
        var pollTask: Task<Void, Never>?
    }

    private struct OpenMeteoResponse: Decodable {
        struct CurrentWeather: Decodable {
            let temperature: Double
            let weathercode: Int
        }
        let current_weather: CurrentWeather
    }

    // MARK: - Lifecycle

    deinit {
        taskBox.pollTask?.cancel()
    }

    // MARK: - Public Methods

    func start() {
        Task { [weak self] in
            await self?.refresh()
        }
        taskBox.pollTask?.cancel()
        taskBox.pollTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1800))
                    guard !Task.isCancelled else { return }
                    await self?.refresh()
                } catch {
                    return
                }
            }
        }
    }

    func teardown() {
        taskBox.pollTask?.cancel()
        taskBox.pollTask = nil
    }

    func refresh() async {
        // Default to Hanoi/Ho Chi Minh Vietnam coordinates (no CoreLocation prompt needed).
        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=21.0285&longitude=105.8542&current_weather=true"
        guard let url = URL(string: urlString) else { return }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return
            }
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            let (text, symbol) = Self.mapWMOWeatherCode(decoded.current_weather.weathercode)
            currentWeather = WeatherSnapshot(
                temperatureCelsius: Int(decoded.current_weather.temperature.rounded()),
                conditionText: text,
                symbolName: symbol
            )
        } catch {
            // Silently keep previous snapshot if offline.
        }
    }

    /// Maps a WMO weather code to a concise Vietnamese description and SF Symbol.
    static func mapWMOWeatherCode(_ code: Int) -> (text: String, symbol: String) {
        switch code {
        case 0:
            return ("Quang đãng", "sun.max.fill")
        case 1, 2:
            return ("Ít mây", "cloud.sun.fill")
        case 3:
            return ("Nhiều mây", "cloud.fill")
        case 45, 48:
            return ("Sương mù", "cloud.fog.fill")
        case 51...67, 80...82:
            return ("Có mưa", "cloud.rain.fill")
        case 71...77, 85, 86:
            return ("Tuyết rơi", "snowflake")
        case 95...99:
            return ("Dông", "cloud.bolt.rain.fill")
        default:
            return ("Mát mẻ", "cloud.sun.fill")
        }
    }
}
