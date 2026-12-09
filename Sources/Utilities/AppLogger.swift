import OSLog

/// Centralized OSLog loggers for all NotchIsland subsystems.
enum AppLogger {
    // MARK: - Properties

    /// Bundle subsystem identifier used across all loggers.
    static let subsystem = "com.quanghuy.NotchIsland"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let window = Logger(subsystem: subsystem, category: "window")
    static let media = Logger(subsystem: subsystem, category: "media")
    static let audio = Logger(subsystem: subsystem, category: "audio")
    static let calendar = Logger(subsystem: subsystem, category: "calendar")
    static let theme = Logger(subsystem: subsystem, category: "theme")
    static let hud = Logger(subsystem: subsystem, category: "hud")
    static let shelf = Logger(subsystem: subsystem, category: "shelf")
}
