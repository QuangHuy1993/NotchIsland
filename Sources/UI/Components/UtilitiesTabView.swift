import SwiftUI

/// Expanded Notch tab hosting Pomodoro timer, lazy System Monitor, Keep Awake (Caffeine), and Quick Scratchpad.
struct UtilitiesTabView: View {
    let pomodoroManager: PomodoroManager
    let statsManager: SystemStatsManager
    let bluetoothManager: BluetoothBatteryManager
    let keepAwakeManager: KeepAwakeManager
    @Bindable var quickNoteManager: QuickNoteManager
    var appState: AppState? = nil
    var updater: GitHubReleaseUpdater? = nil
    var palette: NotchThemePalette = DefaultTheme().palette
    var onBeginTextEditing: (() -> Void)?
    var onEndTextEditing: (() -> Void)?

    @FocusState private var isNoteFocused: Bool

    private var accentTextColor: Color {
        palette.accentColor == ChristmasTheme().palette.accentColor
            || palette.accentColor == DefaultTheme().palette.accentColor
            ? .white : .black
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                pomodoroCard
                systemMonitorCard
            }

            if let appState {
                pillSizeSliderRow(appState: appState)
            }

            quickUtilitiesRow
        }
    }

    // MARK: - Compact Pill Size Slider

    private func pillSizeSliderRow(appState: AppState) -> some View {
        HStack(spacing: 10) {
            compactDimensionSlider(
                icon: "arrow.left.and.right",
                label: "Dài",
                value: Binding(
                    get: { appState.compactPillScale },
                    set: { appState.compactPillScale = $0 }
                ),
                range: AppState.compactPillScaleRange
            )

            compactDimensionSlider(
                icon: "arrow.up.and.down",
                label: "Dày",
                value: Binding(
                    get: { appState.compactPillHeightScale },
                    set: { appState.compactPillHeightScale = $0 }
                ),
                range: AppState.compactPillHeightScaleRange
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func compactDimensionSlider(
        icon: String,
        label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        let span = range.upperBound - range.lowerBound
        let ratio = min(max((value.wrappedValue - range.lowerBound) / span, 0), 1)

        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(palette.secondaryTextColor)

            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.primaryTextColor.opacity(0.9))

            GeometryReader { proxy in
                let trackWidth = max(proxy.size.width, 1)
                let fillWidth = max(ratio > 0 ? 6 : 0, trackWidth * ratio)
                let thumbSize: CGFloat = 11
                let thumbX = min(max(trackWidth * ratio - thumbSize / 2, 0), trackWidth - thumbSize)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.primaryTextColor.opacity(0.16))
                        .frame(height: 5)
                        .overlay(
                            Capsule()
                                .strokeBorder(palette.primaryTextColor.opacity(0.10), lineWidth: 0.5)
                        )

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [palette.accentColor, palette.secondaryAccent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fillWidth, height: 5)

                    Circle()
                        .fill(.white)
                        .frame(width: thumbSize, height: thumbSize)
                        .shadow(color: Color.black.opacity(0.28), radius: 2, y: 1)
                        .offset(x: thumbX)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let t = min(max(Double(drag.location.x / trackWidth), 0), 1)
                            value.wrappedValue = range.lowerBound + t * span
                        }
                )
            }
            .frame(height: 15)

            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(palette.secondaryTextColor)
                .contentTransition(.numericText())
                .frame(width: 31, alignment: .trailing)
        }
    }

    // MARK: - Quick Utilities Row (Keep Awake + Quick Scratchpad)

    private var quickUtilitiesRow: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(SequoiaAnimations.interactiveSpring) {
                    keepAwakeManager.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: keepAwakeManager.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.system(size: 11, weight: .semibold))
                        .symbolEffect(.bounce, value: keepAwakeManager.isActive)
                    Text(keepAwakeManager.isActive ? "Đang giữ sáng" : "Giữ màn hình")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(keepAwakeManager.isActive ? accentTextColor : palette.primaryTextColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(keepAwakeManager.isActive ? palette.accentColor : palette.cardFillColor)
                )
            }
            .buttonStyle(.plain)
            .help("Chống tắt màn hình 1-click (Keep Awake / Caffeine)")

            HStack(spacing: 6) {
                Image(systemName: "note.text")
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.secondaryTextColor)

                TextField("Ghi chú nhanh 1 dòng...", text: $quickNoteManager.noteText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.primaryTextColor)
                    .focused($isNoteFocused)
                    .onSubmit {
                        isNoteFocused = false
                    }
                    .simultaneousGesture(
                        TapGesture().onEnded {
                            onBeginTextEditing?()
                            isNoteFocused = true
                        }
                    )

                if !quickNoteManager.noteText.isEmpty {
                    Button {
                        quickNoteManager.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.secondaryTextColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if let updater {
                updateCheckButton(updater: updater)
            }
        }
    }

    private func updateCheckButton(updater: GitHubReleaseUpdater) -> some View {
        let hasUpdate = updater.availableRelease != nil
        let labelText: String = {
            if updater.isInstalling { return "Đang cài..." }
            if updater.isChecking { return "Kiểm tra..." }
            if let release = updater.availableRelease { return "Cập nhật v\(release.version)" }
            return "v\(updater.currentVersion)"
        }()

        return Button {
            Task {
                if updater.availableRelease != nil {
                    await updater.installAvailableUpdate()
                } else {
                    await updater.checkForUpdates(userInitiated: true)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: hasUpdate ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(labelText)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(hasUpdate ? accentTextColor : palette.primaryTextColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hasUpdate ? palette.accentColor : palette.cardFillColor)
            )
        }
        .buttonStyle(.plain)
        .disabled(updater.isChecking || updater.isInstalling)
        .help(updater.statusMessage ?? "Kiểm tra cập nhật từ GitHub Releases (v\(updater.currentVersion))")
    }

    // MARK: - Pomodoro Card

    private var pomodoroCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Pomodoro", systemImage: "timer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.primaryTextColor.opacity(0.85))
                Spacer()
                Text(pomodoroManager.formattedRemaining())
                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(pomodoroManager.state == .running ? palette.accentColor : palette.primaryTextColor)
                    .contentTransition(.numericText())
            }

            HStack(spacing: 6) {
                presetButton("15p", minutes: 15)
                presetButton("25p", minutes: 25)
                presetButton("45p", minutes: 45)

                Spacer()

                if pomodoroManager.state == .running {
                    actionChip("Tạm dừng") { pomodoroManager.pause() }
                } else if pomodoroManager.state == .paused {
                    actionChip("Tiếp") { pomodoroManager.resume() }
                }
                if pomodoroManager.state != .idle {
                    actionChip("Reset") { pomodoroManager.reset() }
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: 74, alignment: .topLeading)
        .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - System Monitor & Bluetooth Card

    private var systemMonitorCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label("Hệ thống", systemImage: "cpu")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.primaryTextColor.opacity(0.85))
                Spacer()
                if let firstBT = bluetoothManager.devices.first {
                    Label("\(firstBT.batteryPercent)%", systemImage: firstBT.symbolName)
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.green)
                }
            }

            HStack(spacing: 10) {
                statPill(label: "CPU", value: String(format: "%.0f%%", statsManager.snapshot.cpuUsagePercent))
                statPill(
                    label: "RAM",
                    value: String(format: "%.1f/%.0fG", statsManager.snapshot.memoryUsedGB, statsManager.snapshot.memoryTotalGB)
                )
            }

            HStack(spacing: 8) {
                Text(String(format: "↓ %.0f KB/s", statsManager.snapshot.networkDownKBps))
                Text(String(format: "↑ %.0f KB/s", statsManager.snapshot.networkUpKBps))
            }
            .font(.system(size: 9.5).monospacedDigit())
            .foregroundStyle(palette.secondaryTextColor)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: 74, alignment: .topLeading)
        .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func presetButton(_ title: String, minutes: Int) -> some View {
        Button {
            pomodoroManager.start(minutes: minutes)
        } label: {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(palette.primaryTextColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(palette.primaryTextColor.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func actionChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(accentTextColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(palette.accentColor, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func statPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(palette.secondaryTextColor)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(palette.primaryTextColor)
        }
    }
}
