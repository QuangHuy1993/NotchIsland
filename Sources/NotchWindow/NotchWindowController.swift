import AppKit
import SwiftUI

/// Controls the floating `NotchPanel` lifecycle, screen geometry updates, and hit-test bounds.
@MainActor
final class NotchWindowController {
    // MARK: - Properties

    private let appState: AppState
    private let audioManager: AudioDeviceManager
    private let headphoneEQManager: HeadphoneEQManager
    private let calendarManager: CalendarManager
    private let weatherManager: WeatherManager
    private let mediaManager: NowPlayingManager
    private let themeManager: ThemeManager
    private let shelfManager: FileShelfManager
    private let hudManager: MediaKeyTapManager
    private let pomodoroManager: PomodoroManager
    private let statsManager: SystemStatsManager
    private let bluetoothManager: BluetoothBatteryManager
    private let keepAwakeManager: KeepAwakeManager
    private let quickNoteManager: QuickNoteManager
    private let updater: GitHubReleaseUpdater?
    private var panel: NotchPanel?
    private var hostingView: HitTestingHostingView<NotchContainerView>?
    private var effectPanel: EffectOverlayPanel?
    private var layoutState: NotchLayoutState?
    private var currentGeometry: NotchGeometry? { layoutState?.geometry }
    private var activeScreenFrame: CGRect = .zero
    private var activeScreenName: String?
    private var lastRelayoutKey: String?
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?
    nonisolated(unsafe) private var mouseMonitor: Any?
    nonisolated(unsafe) private var localMouseMonitor: Any?
    private var isObservingState = false
    private var lastScrollSwitchTime: ContinuousClock.Instant = .now

    // MARK: - Lifecycle

    init(
        appState: AppState,
        audioManager: AudioDeviceManager,
        headphoneEQManager: HeadphoneEQManager,
        calendarManager: CalendarManager,
        weatherManager: WeatherManager,
        mediaManager: NowPlayingManager,
        themeManager: ThemeManager,
        shelfManager: FileShelfManager,
        hudManager: MediaKeyTapManager,
        pomodoroManager: PomodoroManager,
        statsManager: SystemStatsManager,
        bluetoothManager: BluetoothBatteryManager,
        keepAwakeManager: KeepAwakeManager,
        quickNoteManager: QuickNoteManager,
        updater: GitHubReleaseUpdater? = nil
    ) {
        self.appState = appState
        self.audioManager = audioManager
        self.headphoneEQManager = headphoneEQManager
        self.calendarManager = calendarManager
        self.weatherManager = weatherManager
        self.mediaManager = mediaManager
        self.themeManager = themeManager
        self.shelfManager = shelfManager
        self.hudManager = hudManager
        self.pomodoroManager = pomodoroManager
        self.statsManager = statsManager
        self.bluetoothManager = bluetoothManager
        self.keepAwakeManager = keepAwakeManager
        self.quickNoteManager = quickNoteManager
        self.updater = updater
    }

    deinit {
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
    }

    // MARK: - Public Methods

    /// Initializes and displays the notch panel on the resolved target screen.
    func show() {
        guard let screen = resolveTargetScreen() else {
            AppLogger.window.error("No NSScreen available to display NotchPanel")
            return
        }

        activeScreenName = screen.localizedName
        activeScreenFrame = screen.frame
        let geometry = NotchGeometry.from(
            screen: screen.notchDescriptor,
            externalPlacement: appState.externalPlacement,
            compactPillScale: appState.compactPillScale,
            compactPillHeightScale: appState.compactPillHeightScale
        )
        let layout = NotchLayoutState(geometry: geometry)
        self.layoutState = layout
        self.lastRelayoutKey = relayoutKey()

        let origin = geometry.panelOrigin(in: screen.frame)
        let frame = NSRect(origin: origin, size: geometry.panelMaxSize)

        let panel = NotchPanel(contentRect: frame)
        let rootView = NotchContainerView(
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
            updater: updater,
            layoutState: layout,
            onSetKeyFocus: { [weak self] allow in
                self?.setPanelKeyFocus(allow)
            }
        )
        let hosting = HitTestingHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: geometry.panelMaxSize)
        hosting.interactiveRect = geometry.interactiveRect(isExpanded: appState.isNotchExpanded)
        hosting.onScrollWheel = { [weak self] deltaY, isOption in
            self?.handleScrollWheel(deltaY: deltaY, isOptionPressed: isOption)
        }

        panel.contentView = hosting
        panel.orderFrontRegardless()

        let overlayFrame = effectOverlayFrame(for: screen.frame, geometry: geometry)
        let effectPanel = EffectOverlayPanel(contentRect: overlayFrame)
        let effectHosting = NSHostingView(rootView: EffectOverlayView(themeManager: themeManager, appState: appState))
        effectHosting.frame = NSRect(origin: .zero, size: overlayFrame.size)
        effectPanel.contentView = effectHosting
        effectPanel.orderFrontRegardless()

        self.panel = panel
        self.hostingView = hosting
        self.effectPanel = effectPanel

        observeScreenChanges()
        observeMouseScreenChanges()
        observeAppState()
        updateMousePassthrough(at: NSEvent.mouseLocation)

        AppLogger.window.info(
            "NotchPanel shown on '\(screen.localizedName)' (hasPhysicalNotch=\(geometry.hasPhysicalNotch), size=\(Int(geometry.notchSize.width))x\(Int(geometry.notchSize.height)))"
        )
    }

    /// Recomputes geometry and repositions the panel when displays or settings change,
    /// without recreating the SwiftUI root view so animations and drag gestures stay at 120fps.
    func updateLayout(for explicitScreen: NSScreen? = nil) {
        guard let screen = explicitScreen ?? resolveTargetScreen(), let panel, let hostingView else { return }

        activeScreenName = screen.localizedName
        activeScreenFrame = screen.frame
        let geometry = NotchGeometry.from(
            screen: screen.notchDescriptor,
            externalPlacement: appState.externalPlacement,
            compactPillScale: appState.compactPillScale,
            compactPillHeightScale: appState.compactPillHeightScale
        )
        layoutState?.geometry = geometry

        let origin = geometry.panelOrigin(in: screen.frame)
        let frame = NSRect(origin: origin, size: geometry.panelMaxSize)

        if panel.frame != frame {
            panel.setFrame(frame, display: false)
        }
        let targetHostingFrame = NSRect(origin: .zero, size: geometry.panelMaxSize)
        if hostingView.frame != targetHostingFrame {
            hostingView.frame = targetHostingFrame
        }
        hostingView.interactiveRect = geometry.interactiveRect(isExpanded: appState.isNotchExpanded)

        let overlayFrame = effectOverlayFrame(for: screen.frame, geometry: geometry)
        if let effectPanel, effectPanel.frame != overlayFrame {
            effectPanel.setFrame(overlayFrame, display: false)
        }
    }

    /// Closes the panel and removes observers cleanly.
    func teardown() {
        isObservingState = false
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }

        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        effectPanel?.orderOut(nil)
        effectPanel?.close()
        effectPanel = nil
        hostingView = nil
        layoutState = nil
        activeScreenName = nil
    }

    // MARK: - Private Helpers

    private func setPanelKeyFocus(_ allow: Bool) {
        guard let panel else { return }
        panel.allowKeyFocus = allow
        if allow {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKey()
        }
    }

    private func resolveTargetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        switch appState.displayMode {
        case .followMouse:
            let mouseLoc = NSEvent.mouseLocation
            if let hovered = screens.first(where: { $0.frame.contains(mouseLoc) }) {
                return hovered
            }
            return NSScreen.main ?? screens.first
        case .primary:
            return screens.first
        case let .named(targetName):
            return screens.first(where: { $0.localizedName == targetName }) ?? NSScreen.main ?? screens.first
        }
    }

    private func observeMouseScreenChanges() {
        if mouseMonitor == nil {
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleMouseMoved(at: NSEvent.mouseLocation)
                }
            }
        }
        if localMouseMonitor == nil {
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.handleMouseMoved(at: NSEvent.mouseLocation)
                }
                return event
            }
        }
    }

    private func handleMouseMoved(at mouseLoc: CGPoint) {
        if appState.displayMode == .followMouse,
           !appState.isNotchExpanded,
           !activeScreenFrame.contains(mouseLoc) {
            if let hovered = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }),
               hovered.localizedName != activeScreenName {
                updateLayout(for: hovered)
            }
        }
        updateMousePassthrough(at: mouseLoc)
    }

    private func updateMousePassthrough(at mouseLoc: CGPoint) {
        guard let panel, let currentGeometry else { return }
        let hitRect = currentGeometry.screenInteractiveRect(
            in: activeScreenFrame,
            isExpanded: appState.isNotchExpanded
        )
        let shouldIgnore = !hitRect.contains(mouseLoc)
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }
    }

    private func effectOverlayFrame(for screenFrame: CGRect, geometry: NotchGeometry) -> NSRect {
        let overflowHeight = themeManager.activeTheme.particleConfig?.overflowHeight ?? 90
        let activeHeight = appState.isNotchExpanded ? geometry.expandedSize.height : geometry.compactSize.height
        let width = (appState.isNotchExpanded ? geometry.expandedSize.width : geometry.compactSize.width) + 40
        let x = round(screenFrame.midX - width / 2)
        let y = round(screenFrame.maxY - geometry.topOffset - activeHeight - overflowHeight)
        return NSRect(x: x, y: y, width: width, height: overflowHeight)
    }

    private func handleScrollWheel(deltaY: CGFloat, isOptionPressed: Bool) {
        if isOptionPressed {
            // Throttle Option + Scroll device cycling so trackpad momentum doesn't skip multiple devices at once.
            let now = ContinuousClock.now
            guard lastScrollSwitchTime.duration(to: now) >= .milliseconds(250) else { return }
            lastScrollSwitchTime = now
            let step = deltaY > 0 ? -1 : 1
            audioManager.cycleNextOutputDevice(step: step)
        } else {
            let delta = Float(deltaY) * 0.015
            audioManager.adjustVolume(delta: delta)
        }
    }

    private func observeScreenChanges() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateLayout()
            }
        }
    }

    private func observeAppState() {
        isObservingState = true
        trackExpansionChanges()
    }

    private func relayoutKey() -> String {
        "\(appState.externalPlacement.rawValue)|\(appState.displayMode.storageValue)|\(appState.compactPillScale)|\(appState.compactPillHeightScale)"
    }

    private func trackExpansionChanges() {
        guard isObservingState else { return }
        withObservationTracking {
            let expanded = appState.isNotchExpanded
            let frozen = themeManager.powerObserver.isEffectFrozen
            _ = appState.externalPlacement
            _ = appState.displayMode
            _ = appState.compactPillScale
            _ = appState.compactPillHeightScale
            if let geometry = currentGeometry {
                hostingView?.interactiveRect = geometry.interactiveRect(isExpanded: expanded)
                updateMousePassthrough(at: NSEvent.mouseLocation)
                let overlayFrame = effectOverlayFrame(for: activeScreenFrame, geometry: geometry)
                if let effectPanel, effectPanel.frame != overlayFrame {
                    effectPanel.setFrame(overlayFrame, display: false)
                }
            }
            applyFrozenVisibility(frozen)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let nextKey = self.relayoutKey()
                if nextKey != self.lastRelayoutKey {
                    self.lastRelayoutKey = nextKey
                    self.updateLayout()
                }
                self.trackExpansionChanges()
            }
        }
    }

    private func applyFrozenVisibility(_ frozen: Bool) {
        if frozen {
            appState.collapseNotch()
            panel?.ignoresMouseEvents = true
            panel?.orderOut(nil)
            effectPanel?.orderOut(nil)
            mediaManager.setSuspended(true)
            statsManager.setMonitoringActive(false)
        } else {
            panel?.orderFrontRegardless()
            effectPanel?.orderFrontRegardless()
            mediaManager.setSuspended(false)
            statsManager.setMonitoringActive(statsManager.isEnabled)
        }
    }
}
