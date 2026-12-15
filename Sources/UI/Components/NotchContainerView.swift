import Lottie
import SwiftUI
import UniformTypeIdentifiers

/// Active tab inside the expanded Notch.
enum NotchExpandedTab: String, CaseIterable, Sendable {
    case overview = "Tổng quan"
    case shelf = "Shelf"
    case utilities = "Tiện ích"
}

/// Root SwiftUI container rendered inside `NotchPanel`, morphing smoothly between compact and expanded states.
struct NotchContainerView: View {
    // MARK: - Properties

    @Bindable var appState: AppState
    let audioManager: AudioDeviceManager
    let headphoneEQManager: HeadphoneEQManager
    let calendarManager: CalendarManager
    let weatherManager: WeatherManager
    let mediaManager: NowPlayingManager
    let themeManager: ThemeManager
    let shelfManager: FileShelfManager
    let hudManager: MediaKeyTapManager
    let pomodoroManager: PomodoroManager
    let statsManager: SystemStatsManager
    let bluetoothManager: BluetoothBatteryManager
    let keepAwakeManager: KeepAwakeManager
    let quickNoteManager: QuickNoteManager
    var updater: GitHubReleaseUpdater? = nil
    let layoutState: NotchLayoutState
    var onSetKeyFocus: ((Bool) -> Void)?

    private var geometry: NotchGeometry { layoutState.geometry }

    @State private var hoverDebouncer = HoverDebouncer()
    @State private var selectedTab: NotchExpandedTab = .overview

    private static let compactTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var activeTheme: any NotchTheme { themeManager.activeTheme }
    private var palette: NotchThemePalette { activeTheme.palette }
    private var isAnimatingEffects: Bool {
        themeManager.shouldAnimateEffects(isExpanded: appState.isNotchExpanded)
    }

    private var activeSize: CGSize {
        if appState.isNotchExpanded {
            return geometry.expandedSize
        }
        if !geometry.hasPhysicalNotch && mediaManager.currentTrack == nil {
            // Snug compact pill when no music is playing on external monitors, scaled by user preference.
            let snugWidth = min(186 * CGFloat(appState.compactPillScale), geometry.compactSize.width)
            return CGSize(width: max(150, snugWidth), height: geometry.compactSize.height)
        }
        return geometry.compactSize
    }

    private var topCornerRadius: CGFloat {
        let pillRadius = min(22, geometry.compactSize.height / 2)
        return appState.isNotchExpanded ? 22 : pillRadius
    }

    private var bottomCornerRadius: CGFloat {
        let pillRadius = min(22, geometry.compactSize.height / 2)
        return appState.isNotchExpanded ? 24 : pillRadius
    }

    private var topInset: CGFloat {
        0
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
                .frame(width: geometry.panelMaxSize.width, height: geometry.panelMaxSize.height)

            notchSurface
                .frame(width: activeSize.width, height: activeSize.height)
                .animation(SequoiaAnimations.notchSpring, value: appState.isNotchExpanded)
                .animation(.easeInOut(duration: 0.35), value: themeManager.activeThemeID)
                .onHover(perform: handleHover)
                .onTapGesture(perform: handleTap)
                .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                    handleNotchDragDrop(providers: providers)
                }
        }
        .frame(width: geometry.panelMaxSize.width, height: geometry.panelMaxSize.height, alignment: .top)
        .onChange(of: appState.isNotchExpanded) { _, expanded in
            onSetKeyFocus?(expanded && selectedTab == .utilities)
            syncMonitorPolling(expanded: expanded, tab: selectedTab)
        }
        .onChange(of: selectedTab) { _, tab in
            onSetKeyFocus?(appState.isNotchExpanded && tab == .utilities)
            syncMonitorPolling(expanded: appState.isNotchExpanded, tab: tab)
        }
    }

    // MARK: - Subviews

    private var notchSurface: some View {
        let shape = NotchShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: bottomCornerRadius,
            topInset: topInset
        )

        let shadowColor: Color = Color.black.opacity(appState.isNotchExpanded ? 0.24 : 0.18)
        let shadowRadius: CGFloat = appState.isNotchExpanded ? 10 : 5
        let shadowY: CGFloat = appState.isNotchExpanded ? 4 : 2

        return ZStack {
            if appState.isNotchExpanded {
                if activeTheme.id == DefaultTheme.themeID {
                    shape
                        .fill(.ultraThinMaterial)
                        .shadow(color: shadowColor, radius: shadowRadius, y: shadowY)
                    shape.fill(
                        LinearGradient(
                            colors: [palette.expandedTopColor, palette.expandedBottomColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                } else {
                    shape.fill(
                        LinearGradient(
                            colors: [palette.expandedTopColor, palette.expandedBottomColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: shadowColor, radius: shadowRadius, y: shadowY)
                }
                if let particleConfig = activeTheme.particleConfig {
                    ParticleEffectView(config: particleConfig, isAnimating: isAnimatingEffects)
                        .clipShape(shape)
                }
            } else {
                shape
                    .fill(palette.compactBackground)
                    .shadow(color: shadowColor, radius: shadowRadius, y: shadowY)
            }

            if appState.isNotchExpanded {
                shape
                    .stroke(palette.borderColor, lineWidth: 1)
                expandedContent
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            } else {
                if palette.compactGlowColor != .clear {
                    shape.stroke(palette.compactGlowColor, lineWidth: 1)
                } else {
                    // Crisp subtle rim keeps the floating pill visible on any wallpaper.
                    shape.stroke(Color.white.opacity(0.20), lineWidth: 1)
                }
                compactContent
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topLeading) {
            compactVectorDecoration(image: themeManager.leftCompactImage(), alignment: .leading)
        }
        .overlay(alignment: .topTrailing) {
            compactVectorDecoration(image: themeManager.rightCompactImage(), alignment: .trailing)
        }
        .overlay(alignment: .bottom) {
            if activeTheme.hasFestiveBorderLights && appState.isNotchExpanded {
                FestiveBorderLightsView(themeID: activeTheme.id, isAnimating: isAnimatingEffects)
                    .padding(.bottom, 4)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if appState.isNotchExpanded, let image = themeManager.bottomLeftExpandedImage() {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    .padding(.leading, 8)
                    .padding(.bottom, 6)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if appState.isNotchExpanded, let image = themeManager.bottomRightExpandedImage() {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    .padding(.trailing, 8)
                    .padding(.bottom, 6)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func compactVectorDecoration(image: NSImage?, alignment: HorizontalAlignment) -> some View {
        if let image {
            let size: CGFloat = appState.isNotchExpanded ? 24 : 15
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .offset(
                    x: alignment == .leading ? (appState.isNotchExpanded ? 6 : 4) : (appState.isNotchExpanded ? -6 : -4),
                    y: appState.isNotchExpanded ? 6 : 4
                )
                .allowsHitTesting(false)
        }
    }

    enum CompactStatsTier: Equatable, Sendable {
        case none
        case cpuAndGPU
        case cpuGPUAndRAM
    }

    /// Computes how many system stats fit beside active media & clock based on pill width.
    nonisolated static func compactStatsTierBesideMedia(pillWidth: CGFloat, hasPhysicalNotch: Bool) -> CompactStatsTier {
        guard !hasPhysicalNotch else { return .none }
        if pillWidth >= 372 { return .cpuGPUAndRAM }
        if pillWidth >= 324 { return .cpuAndGPU }
        return .none
    }

    /// Returns `true` when the compact pill is wide enough to show CPU/GPU stats alongside active media & clock.
    nonisolated static func shouldShowCompactStatsBesideMedia(pillWidth: CGFloat, hasPhysicalNotch: Bool) -> Bool {
        compactStatsTierBesideMedia(pillWidth: pillWidth, hasPhysicalNotch: hasPhysicalNotch) != .none
    }

    private func compactStatsLabel(for tier: CompactStatsTier) -> String {
        let cpu = statsManager.snapshot.cpuUsagePercent
        let ram = statsManager.snapshot.memoryUsedGB
        switch tier {
        case .none:
            return ""
        case .cpuAndGPU:
            if let gpu = statsManager.snapshot.gpuUsagePercent {
                return String(format: "C %.0f%% · G %.0f%%", cpu, gpu)
            }
            return String(format: "C %.0f%% · %.0fG", cpu, ram)
        case .cpuGPUAndRAM:
            if let gpu = statsManager.snapshot.gpuUsagePercent {
                return String(format: "C %.0f%% · G %.0f%% · %.1fG", cpu, gpu, ram)
            }
            return String(format: "C %.0f%% · %.1fG", cpu, ram)
        }
    }

    private var compactContent: some View {
        let hasDeco = themeManager.leftCompactImage() != nil
        let sidePad: CGFloat = hasDeco ? 20 : 10
        let hScale = CGFloat(appState.compactPillHeightScale)
        let fontSize = min(max(9.5 * (0.94 + (hScale - 1.0) * 0.28), 8.8), 12.0)
        let artSize = min(max(16 * (0.94 + (hScale - 1.0) * 0.35), 14), 22)

        if geometry.hasPhysicalNotch {
            // Snug cute pill right below MacBook notch:
            // - With music: visualizer (no title) + RAM (e.g. 23.1G) + time/lunar date.
            // - Without music: CPU · GPU · RAM when wide enough, or RAM when compact.
            let compactTime = Self.compactTimeFormatter.string(from: calendarManager.currentDate)
            let showLunar = mediaManager.currentTrack == nil || activeSize.width >= 225
            let rightLabel = showLunar
                ? "\(compactTime) · \(calendarManager.currentLunarDate.shortDisplay)"
                : compactTime

            return AnyView(
                HStack(spacing: 5) {
                    compactLeftEar(
                        fontSize: min(fontSize, 9.5),
                        artSize: min(artSize, 14),
                        titleMaxWidth: 0,
                        showTitle: false
                    )
                    .padding(.leading, hasDeco ? 18 : 10)

                    if mediaManager.currentTrack != nil && statsManager.isEnabled && activeSize.width >= 195 {
                        Text(String(format: "%.1fG", statsManager.snapshot.memoryUsedGB))
                            .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(palette.secondaryTextColor)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    Text(rightLabel)
                        .font(.system(size: min(fontSize, 9.5), weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.primaryTextColor)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .padding(.trailing, hasDeco ? 18 : 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            )
        }

        let statsTier = statsManager.isEnabled
            ? Self.compactStatsTierBesideMedia(pillWidth: activeSize.width, hasPhysicalNotch: geometry.hasPhysicalNotch)
            : .none
        let titleMaxWidth: CGFloat = switch statsTier {
        case .none:
            76 * CGFloat(appState.compactPillScale)
        case .cpuAndGPU:
            max(64, activeSize.width - 262)
        case .cpuGPUAndRAM:
            max(60, activeSize.width - 304)
        }

        return AnyView(
            HStack(spacing: 6) {
                compactLeftEar(
                    fontSize: fontSize,
                    artSize: artSize,
                    titleMaxWidth: titleMaxWidth,
                    showTitle: true
                )
                .padding(.leading, sidePad)

                Spacer(minLength: 4)

                if mediaManager.currentTrack != nil && statsTier != .none {
                    Text(compactStatsLabel(for: statsTier))
                        .font(.system(size: max(8.5, fontSize - 0.5), weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.secondaryTextColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.cardFillColor, in: Capsule())
                        .lineLimit(1)

                    Spacer(minLength: 4)
                }

                // Right ear: Compact Clock & Lunar Date
                Text("\(Self.compactTimeFormatter.string(from: calendarManager.currentDate)) · \(calendarManager.currentLunarDate.shortDisplay)")
                    .font(.system(size: fontSize, weight: .semibold).monospacedDigit())
                    .foregroundStyle(palette.primaryTextColor)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .padding(.trailing, sidePad)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        )
    }

    @ViewBuilder
    private func compactLeftEar(
        fontSize: CGFloat,
        artSize: CGFloat,
        titleMaxWidth: CGFloat,
        showTitle: Bool
    ) -> some View {
        Group {
            if let hud = hudManager.activeHUD {
                Label("\(Int((hud.kind.normalizedLevel * 100).rounded()))%", systemImage: hud.kind.symbolName)
                    .font(.system(size: fontSize, weight: .semibold).monospacedDigit())
                    .foregroundStyle(palette.accentColor)
            } else if let track = mediaManager.currentTrack {
                HStack(spacing: 5) {
                    if let art = mediaManager.artworkImage {
                        Image(nsImage: art)
                            .resizable()
                            .scaledToFill()
                            .frame(width: artSize, height: artSize)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    } else {
                        Image(systemName: track.source == .youtubeMusic ? "music.note" : "play.fill")
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(palette.accentColor)
                    }

                    if showTitle {
                        Text(track.title)
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(palette.primaryTextColor)
                            .lineLimit(1)
                            .frame(maxWidth: titleMaxWidth, alignment: .leading)
                    }

                    AudioVisualizerView(
                        isPlaying: track.isPlaying,
                        primaryColor: palette.accentColor,
                        secondaryColor: palette.secondaryAccent,
                        barCount: 5
                    )
                    .frame(width: 18, height: 13)

                    if headphoneEQManager.isEnabled && headphoneEQManager.match.shouldApplyEQ {
                        Circle()
                            .fill(headphoneEQManager.isEQActive ? Color.green : Color.white.opacity(0.35))
                            .frame(width: 5, height: 5)
                            .help(headphoneEQManager.activeProfile.displayName)
                    }
                }
            } else if pomodoroManager.state == .running {
                Label(pomodoroManager.formattedRemaining(), systemImage: "timer")
                    .font(.system(size: fontSize, weight: .semibold).monospacedDigit())
                    .foregroundStyle(palette.accentColor)
            } else if keepAwakeManager.isActive {
                Label("Awake", systemImage: "cup.and.saucer.fill")
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(palette.accentColor)
            } else if geometry.hasPhysicalNotch {
                Text(compactMacBookIdleStatsLabel)
                    .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(palette.secondaryTextColor)
                    .lineLimit(1)
            } else {
                Text(compactExternalIdleStatsLabel)
                    .font(.system(size: max(8.5, fontSize - 0.5), weight: .semibold).monospacedDigit())
                    .foregroundStyle(palette.secondaryTextColor)
                    .lineLimit(1)
            }
        }
    }

    private var compactMacBookIdleStatsLabel: String {
        let cpu = statsManager.snapshot.cpuUsagePercent
        let ram = statsManager.snapshot.memoryUsedGB
        if activeSize.width >= 200 {
            if let gpu = statsManager.snapshot.gpuUsagePercent {
                return String(format: "C %.0f%% · G %.0f%% · %.0fG", cpu, gpu, ram)
            }
            return String(format: "C %.0f%% · %.1fG", cpu, ram)
        }
        return String(format: "%.1fG", ram)
    }

    private var compactExternalIdleStatsLabel: String {
        let cpu = statsManager.snapshot.cpuUsagePercent
        let ram = statsManager.snapshot.memoryUsedGB
        if activeSize.width >= 245 {
            return compactStatsLabel(for: .cpuGPUAndRAM)
        }
        if activeSize.width >= 200 {
            return String(format: "C %.0f%% · %.1fG", cpu, ram)
        }
        return String(format: "%.1fG", ram)
    }

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let lottieAnim = themeManager.expandedLottieAnimation() {
                    LottieView(animation: lottieAnim)
                        .playbackMode(isAnimatingEffects ? .playing(.toProgress(1, loopMode: .loop)) : .paused)
                        .frame(width: 20, height: 20)
                        .allowsHitTesting(false)
                } else {
                    Image(systemName: "rectangle.topthird.inset.filled")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.accentColor)
                }

                tabSwitcher

                Spacer()

                quickThemeSelector
            }

            if let hud = hudManager.activeHUD {
                CustomHUDView(item: hud, accentColor: palette.accentColor)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            switch selectedTab {
            case .overview:
                AudioSwitcherBar(audioManager: audioManager, palette: palette)
                HeadphoneEQBar(eqManager: headphoneEQManager, palette: palette)
                MusicTabView(mediaManager: mediaManager, palette: palette)
                CalendarTabView(
                    calendarManager: calendarManager,
                    weatherManager: weatherManager,
                    palette: palette
                )
            case .shelf:
                FileShelfView(shelfManager: shelfManager, palette: palette)
            case .utilities:
                UtilitiesTabView(
                    pomodoroManager: pomodoroManager,
                    statsManager: statsManager,
                    bluetoothManager: bluetoothManager,
                    keepAwakeManager: keepAwakeManager,
                    quickNoteManager: quickNoteManager,
                    appState: appState,
                    updater: updater,
                    palette: palette,
                    onBeginTextEditing: { onSetKeyFocus?(true) },
                    onEndTextEditing: { onSetKeyFocus?(false) }
                )
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var tabSwitcher: some View {
        HStack(spacing: 3) {
            ForEach(NotchExpandedTab.allCases, id: \.self) { tab in
                let active = selectedTab == tab
                Button {
                    withAnimation(SequoiaAnimations.interactiveSpring) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(active ? palette.primaryTextColor : palette.secondaryTextColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(active ? palette.primaryTextColor.opacity(0.14) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var quickThemeSelector: some View {
        HStack(spacing: 3) {
            ForEach(themeManager.availableThemes, id: \.id) { theme in
                let isSelected = theme.id == themeManager.activeThemeID
                Button {
                    withAnimation(SequoiaAnimations.interactiveSpring) {
                        _ = themeManager.selectTheme(id: theme.id)
                    }
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: theme.symbolName)
                            .font(.system(size: 9, weight: .semibold))
                        Text(theme.displayName)
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(isSelected ? (theme.id == ChristmasTheme.themeID || theme.id == DefaultTheme.themeID ? Color.white : Color.black) : palette.secondaryTextColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(isSelected ? palette.accentColor : Color.white.opacity(0.08))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Interactions

    private func handleHover(_ hovering: Bool) {
        themeManager.setHovering(hovering)
        if hovering {
            hoverDebouncer.schedule(delay: SequoiaAnimations.hoverEnterDelay) {
                appState.expandNotch()
            }
        } else {
            hoverDebouncer.schedule(delay: SequoiaAnimations.hoverExitDelay) {
                appState.collapseNotch()
            }
        }
    }

    private func handleTap() {
        hoverDebouncer.cancel()
        if !appState.isNotchExpanded {
            appState.expandNotch()
        }
    }

    private func handleNotchDragDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                guard let urlData = data as? Data,
                      let url = URL(dataRepresentation: urlData, relativeTo: nil)
                else { return }
                Task { @MainActor in
                    shelfManager.addFiles(urls: [url])
                    selectedTab = .shelf
                    appState.expandNotch()
                }
            }
        }
        return accepted
    }

    private func syncMonitorPolling(expanded: Bool, tab: NotchExpandedTab) {
        // Keep a lightweight sample active when enabled so compact CPU/RAM stays fresh,
        // or turn off immediately when user disables System Monitor.
        statsManager.setMonitoringActive(statsManager.isEnabled)
    }
}
