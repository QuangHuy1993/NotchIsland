import AppKit

/// Abstraction over `NSStatusBar` so `MenuBarController` can be unit-tested without WindowServer.
@MainActor
protocol StatusBarDriver: AnyObject {
    /// Creates and displays a status item with the provided menu.
    func install(menu: NSMenu)
    /// Removes the active status item from the status bar.
    func remove()
    /// Whether a status item is currently installed.
    var isInstalled: Bool { get }
}

/// Production driver backed by `NSStatusBar.system`.
@MainActor
final class SystemStatusBarDriver: StatusBarDriver {
    // MARK: - Properties

    private let statusBar: NSStatusBar
    private var statusItem: NSStatusItem?

    var isInstalled: Bool { statusItem != nil }

    // MARK: - Lifecycle

    init(statusBar: NSStatusBar = .system) {
        self.statusBar = statusBar
    }

    // MARK: - Public Methods

    func install(menu: NSMenu) {
        guard statusItem == nil else { return }

        let item = statusBar.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(
                systemSymbolName: "rectangle.topthird.inset.filled",
                accessibilityDescription: "NotchIsland"
            )
            image?.isTemplate = true
            button.image = image
            button.toolTip = "NotchIsland"
        } else {
            AppLogger.app.error("Failed to retrieve NSStatusBarButton during setup")
        }

        item.menu = menu
        statusItem = item
    }

    func remove() {
        guard let item = statusItem else { return }
        statusBar.removeStatusItem(item)
        statusItem = nil
    }
}

/// Manages the macOS Menu Bar status item and its dropdown menu.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    // MARK: - Properties

    private let driver: StatusBarDriver
    private let appState: AppState
    private let themeManager: ThemeManager?
    private let updater: GitHubReleaseUpdater?
    private let onOpenSettings: (() -> Void)?
    private let onQuit: () -> Void
    private(set) var currentMenu: NSMenu?
    private weak var toggleMenuItem: NSMenuItem?
    private weak var updateMenuItem: NSMenuItem?
    private weak var autoSeasonalItem: NSMenuItem?
    private weak var displaySubmenu: NSMenu?
    private var themeMenuItems: [String: NSMenuItem] = [:]

    // MARK: - Lifecycle

    /// Creates a MenuBarController bound to the shared app state.
    /// - Parameters:
    ///   - driver: Status bar driver (`SystemStatusBarDriver` in production).
    ///   - appState: Observable application state.
    ///   - themeManager: Optional `ThemeManager` for 1-click seasonal theme switching.
    ///   - updater: Optional `GitHubReleaseUpdater` for checking/installing GitHub Releases.
    ///   - onOpenSettings: Optional closure invoked when Settings... is clicked.
    ///   - onQuit: Closure invoked when the user selects Quit.
    init(
        driver: StatusBarDriver = SystemStatusBarDriver(),
        appState: AppState,
        themeManager: ThemeManager? = nil,
        updater: GitHubReleaseUpdater? = nil,
        onOpenSettings: (() -> Void)? = nil,
        onQuit: @escaping () -> Void = { NSApp.terminate(nil) }
    ) {
        self.driver = driver
        self.appState = appState
        self.themeManager = themeManager
        self.updater = updater
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        super.init()
    }

    // MARK: - Public Methods

    /// Creates and configures the status item in the macOS Menu Bar.
    func setup() {
        guard !driver.isInstalled else { return }
        let menu = buildMenu()
        currentMenu = menu
        driver.install(menu: menu)
        AppLogger.app.info("MenuBar status item initialized")
    }

    /// Removes the status item from the Menu Bar and clears references.
    func teardown() {
        guard driver.isInstalled || currentMenu != nil else { return }
        driver.remove()
        currentMenu = nil
        toggleMenuItem = nil
        updateMenuItem = nil
        autoSeasonalItem = nil
        displaySubmenu = nil
        themeMenuItems.removeAll()
        AppLogger.app.info("MenuBar status item removed")
    }

    /// Updates menu item labels and theme checkmarks to stay synchronized with state.
    func syncMenuLabels() {
        toggleMenuItem?.title = appState.isNotchExpanded ? "Collapse Notch" : "Expand Notch"
        if let updater {
            if let release = updater.availableRelease {
                updateMenuItem?.title = "Cập nhật lên v\(release.version)..."
            } else {
                updateMenuItem?.title = "Kiểm tra cập nhật..."
            }
        }
        if let themeManager {
            for (id, item) in themeMenuItems {
                item.state = (id == themeManager.activeThemeID) ? .on : .off
            }
            autoSeasonalItem?.state = themeManager.autoSeasonalEnabled ? .on : .off
        }
    }

    // MARK: - Private Helpers

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let headerItem = NSMenuItem(title: "NotchIsland v\(version)", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        menu.addItem(.separator())

        let toggleItem = NSMenuItem(
            title: appState.isNotchExpanded ? "Collapse Notch" : "Expand Notch",
            action: #selector(handleToggleNotch),
            keyEquivalent: "n"
        )
        toggleItem.keyEquivalentModifierMask = [.command, .shift]
        toggleItem.target = self
        menu.addItem(toggleItem)
        self.toggleMenuItem = toggleItem

        if let themeManager {
            let themeRootItem = NSMenuItem(title: "Theme (Giao diện)", action: nil, keyEquivalent: "")
            let themeSubmenu = NSMenu()
            themeSubmenu.autoenablesItems = false

            for theme in themeManager.availableThemes {
                let item = NSMenuItem(
                    title: theme.displayName,
                    action: #selector(handleSelectTheme(_:)),
                    keyEquivalent: ""
                )
                item.representedObject = theme.id
                item.state = (theme.id == themeManager.activeThemeID) ? .on : .off
                item.target = self
                themeSubmenu.addItem(item)
                themeMenuItems[theme.id] = item
            }

            themeSubmenu.addItem(.separator())
            let autoItem = NSMenuItem(
                title: "Tự động theo mùa (Noel / Tết)",
                action: #selector(handleToggleAutoSeasonal),
                keyEquivalent: ""
            )
            autoItem.state = themeManager.autoSeasonalEnabled ? .on : .off
            autoItem.target = self
            themeSubmenu.addItem(autoItem)
            self.autoSeasonalItem = autoItem

            themeRootItem.submenu = themeSubmenu
            menu.addItem(themeRootItem)
        }

        let displayRootItem = NSMenuItem(title: "Màn hình & Vị trí", action: nil, keyEquivalent: "")
        let displaySubmenu = NSMenu()
        displaySubmenu.autoenablesItems = false
        displaySubmenu.delegate = self
        self.displaySubmenu = displaySubmenu
        rebuildDisplaySubmenu()

        displayRootItem.submenu = displaySubmenu
        menu.addItem(displayRootItem)

        let settingsItem = NSMenuItem(
            title: "Settings...",
            action: #selector(handleOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        if updater != nil {
            let updateItem = NSMenuItem(
                title: "Kiểm tra cập nhật...",
                action: #selector(handleCheckOrInstallUpdate),
                keyEquivalent: ""
            )
            updateItem.target = self
            menu.addItem(updateItem)
            self.updateMenuItem = updateItem
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit NotchIsland",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func handleToggleNotch() {
        appState.toggleNotch()
        syncMenuLabels()
    }

    @objc private func handleSelectTheme(_ sender: NSMenuItem) {
        guard let themeID = sender.representedObject as? String else { return }
        _ = themeManager?.selectTheme(id: themeID)
        syncMenuLabels()
    }

    @objc private func handleToggleAutoSeasonal() {
        themeManager?.autoSeasonalEnabled.toggle()
        syncMenuLabels()
    }

    func menuWillOpen(_ menu: NSMenu) {
        syncMenuLabels()
        if menu == displaySubmenu || menu == currentMenu {
            rebuildDisplaySubmenu()
        }
    }

    private func rebuildDisplaySubmenu() {
        guard let displaySubmenu else { return }
        displaySubmenu.removeAllItems()

        let followMouseItem = NSMenuItem(
            title: "Theo con trỏ chuột (Đa màn hình)",
            action: #selector(handleSelectFollowMouse),
            keyEquivalent: ""
        )
        followMouseItem.state = (appState.displayMode == .followMouse) ? .on : .off
        followMouseItem.target = self
        displaySubmenu.addItem(followMouseItem)

        let primaryItem = NSMenuItem(
            title: "Màn hình chính",
            action: #selector(handleSelectPrimaryScreen),
            keyEquivalent: ""
        )
        primaryItem.state = (appState.displayMode == .primary) ? .on : .off
        primaryItem.target = self
        displaySubmenu.addItem(primaryItem)

        var seenNames = Set<String>()
        for screen in NSScreen.screens {
            let name = screen.localizedName
            guard !name.isEmpty, seenNames.insert(name).inserted else { continue }
            let item = NSMenuItem(
                title: name,
                action: #selector(handleSelectNamedScreen(_:)),
                keyEquivalent: ""
            )
            item.representedObject = name
            item.state = (appState.displayMode == .named(name)) ? .on : .off
            item.target = self
            displaySubmenu.addItem(item)
        }

        displaySubmenu.addItem(.separator())
        for placement in ExternalDisplayPlacement.allCases {
            let pItem = NSMenuItem(
                title: "Màn hình rời: \(placement.rawValue)",
                action: #selector(handleSelectPlacement(_:)),
                keyEquivalent: ""
            )
            pItem.representedObject = placement.rawValue
            pItem.state = (appState.externalPlacement == placement) ? .on : .off
            pItem.target = self
            displaySubmenu.addItem(pItem)
        }
    }

    @objc private func handleSelectFollowMouse() {
        appState.displayMode = .followMouse
        rebuildDisplaySubmenu()
    }

    @objc private func handleSelectPrimaryScreen() {
        appState.displayMode = .primary
        rebuildDisplaySubmenu()
    }

    @objc private func handleSelectNamedScreen(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        appState.displayMode = .named(name)
        rebuildDisplaySubmenu()
    }

    @objc private func handleSelectPlacement(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let placement = ExternalDisplayPlacement(rawValue: raw)
        else { return }
        appState.externalPlacement = placement
        rebuildDisplaySubmenu()
    }

    @objc private func handleOpenSettings() {
        appState.requestSettings()
        onOpenSettings?()
    }

    @objc private func handleCheckOrInstallUpdate() {
        guard let updater else { return }
        Task { @MainActor [weak self] in
            if updater.availableRelease != nil {
                await updater.installAvailableUpdate()
            } else {
                await updater.checkForUpdates(userInitiated: true)
                self?.syncMenuLabels()
                if updater.availableRelease != nil {
                    self?.onOpenSettings?()
                }
            }
        }
    }

    @objc private func handleQuit() {
        AppLogger.app.info("Quit requested from MenuBar")
        onQuit()
    }
}
