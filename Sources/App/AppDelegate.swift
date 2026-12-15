import AppKit

/// Application delegate managing lifecycle and background accessory policy.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // MARK: - Properties

    let appState = AppState()
    let audioManager = AudioDeviceManager()
    let headphoneEQManager: HeadphoneEQManager
    let calendarManager = CalendarManager()
    let weatherManager = WeatherManager()
    let mediaManager = NowPlayingManager()
    let powerObserver: PowerStateObserver
    let themeManager: ThemeManager
    let shelfManager = FileShelfManager()
    let hudManager: MediaKeyTapManager
    let pomodoroManager = PomodoroManager()
    let statsManager = SystemStatsManager()
    let bluetoothManager = BluetoothBatteryManager()
    let keepAwakeManager = KeepAwakeManager()
    let quickNoteManager = QuickNoteManager()
    let launchManager = LaunchAtLoginManager()
    let updater = GitHubReleaseUpdater()
    private var menuBarController: MenuBarController?
    private var notchWindowController: NotchWindowController?
    private var settingsWindowController: SettingsWindowController?

    // MARK: - Lifecycle

    override init() {
        let power = PowerStateObserver()
        self.powerObserver = power
        self.themeManager = ThemeManager(powerObserver: power)
        self.hudManager = MediaKeyTapManager(audioManager: audioManager)
        self.headphoneEQManager = HeadphoneEQManager(audioManager: audioManager)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Enforce accessory policy in code so running directly via `swift run`
        // (without an .app Info.plist) also stays hidden from the Dock.
        NSApp.setActivationPolicy(.accessory)

        powerObserver.start()
        audioManager.start()
        headphoneEQManager.start()
        calendarManager.start()
        if Bundle.main.bundleURL.pathExtension == "app",
           calendarManager.authorizationStatus == .notDetermined {
            Task { [weak self] in
                await self?.calendarManager.requestCalendarAccess()
            }
        }
        weatherManager.start()
        themeManager.start()
        themeManager.applyAutoScheduleIfEnabled(
            date: calendarManager.currentDate,
            lunarDate: calendarManager.currentLunarDate
        )
        BrowserAppleEventsConfigurator.enableForDefaultAndInstalledBrowsersIfNeeded()
        mediaManager.start()
        shelfManager.start()
        hudManager.start()
        bluetoothManager.start()
        statsManager.setMonitoringActive(statsManager.isEnabled)
        updater.start()

        let settingsController = SettingsWindowController { [unowned self] in
            SettingsView(
                launchManager: self.launchManager,
                appState: self.appState,
                themeManager: self.themeManager,
                audioManager: self.audioManager,
                headphoneEQManager: self.headphoneEQManager,
                calendarManager: self.calendarManager,
                shelfManager: self.shelfManager,
                hudManager: self.hudManager,
                pomodoroManager: self.pomodoroManager,
                statsManager: self.statsManager,
                bluetoothManager: self.bluetoothManager,
                updater: self.updater
            )
        }
        settingsWindowController = settingsController

        let controller = MenuBarController(
            appState: appState,
            themeManager: themeManager,
            updater: updater,
            onOpenSettings: { [weak settingsController] in
                settingsController?.show()
            }
        )
        controller.setup()
        menuBarController = controller

        let windowController = NotchWindowController(
            appState: appState,
            audioManager: audioManager,
            headphoneEQManager: headphoneEQManager,
            calendarManager: calendarManager,
            weatherManager: weatherManager,
            mediaManager: mediaManager,
            themeManager: themeManager,
            shelfManager: shelfManager,
            hudManager: hudManager,
            pomodoroManager: pomodoroManager,
            statsManager: statsManager,
            bluetoothManager: bluetoothManager,
            keepAwakeManager: keepAwakeManager,
            quickNoteManager: quickNoteManager,
            updater: updater
        )
        windowController.show()
        notchWindowController = windowController

        AppLogger.app.info("NotchIsland launched (Phase 7)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        settingsWindowController?.teardown()
        settingsWindowController = nil
        updater.teardown()
        notchWindowController?.teardown()
        notchWindowController = nil
        statsManager.setMonitoringActive(false)
        keepAwakeManager.disable()
        bluetoothManager.teardown()
        hudManager.teardown()
        pomodoroManager.reset()
        mediaManager.teardown()
        themeManager.teardown()
        headphoneEQManager.teardown()
        powerObserver.teardown()
        weatherManager.teardown()
        calendarManager.teardown()
        audioManager.teardown()
        menuBarController?.teardown()
        menuBarController = nil
        AppLogger.app.info("NotchIsland terminated cleanly")
    }
}
