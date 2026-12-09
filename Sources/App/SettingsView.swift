import SwiftUI

/// Multi-tab macOS Sequoia preferences view for NotchIsland.
struct SettingsView: View {
    // MARK: - Properties

    let launchManager: LaunchAtLoginManager
    let appState: AppState
    let themeManager: ThemeManager
    let audioManager: AudioDeviceManager
    let calendarManager: CalendarManager
    let shelfManager: FileShelfManager
    let hudManager: MediaKeyTapManager
    let pomodoroManager: PomodoroManager
    let statsManager: SystemStatsManager
    let bluetoothManager: BluetoothBatteryManager
    let updater: GitHubReleaseUpdater

    // MARK: - Body

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("Chung", systemImage: "gearshape") }
            themesTab
                .tabItem { Label("Giao diện", systemImage: "paintpalette") }
            mediaAudioTab
                .tabItem { Label("Nhạc & Loa", systemImage: "music.note") }
            modulesTab
                .tabItem { Label("Tiện ích", systemImage: "square.grid.2x2") }
        }
        .frame(width: 500, height: 360)
        .padding(16)
    }

    private var uniqueScreenNames: [String] {
        var seen = Set<String>()
        return NSScreen.screens.compactMap { screen in
            let name = screen.localizedName
            guard !name.isEmpty, seen.insert(name).inserted else { return nil }
            return name
        }
    }

    // MARK: - Tabs

    private var generalTab: some View {
        Form {
            Section("Màn hình rời & Chế độ vỏ sò (Clamshell)") {
                Picker("Vị trí trên màn hình rời", selection: Binding(
                    get: { appState.externalPlacement },
                    set: { appState.externalPlacement = $0 }
                )) {
                    ForEach(ExternalDisplayPlacement.allCases, id: \.self) { placement in
                        Text(placement.rawValue).tag(placement)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Hiển thị ở màn hình", selection: Binding(
                    get: { appState.displayMode.storageValue },
                    set: { appState.displayMode = DisplaySelectionMode.from(storageValue: $0) }
                )) {
                    Text("Theo con trỏ chuột (Tự động)").tag("followMouse")
                    Text("Màn hình chính").tag("primary")
                    ForEach(uniqueScreenNames, id: \.self) { name in
                        Text(name).tag("named:\(name)")
                    }
                }
            }

            Section("Khởi động") {
                Toggle(
                    "Mở cùng macOS (Launch at Login)",
                    isOn: Binding(
                        get: { launchManager.isEnabled },
                        set: { _ = launchManager.setEnabled($0) }
                    )
                )
                if let error = launchManager.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Cập nhật tự động (GitHub Releases)") {
                LabeledContent("Phiên bản hiện tại", value: "v\(updater.currentVersion)")

                TextField(
                    "GitHub Repo (owner/repo)",
                    text: Binding(
                        get: { updater.repoSlug },
                        set: { updater.repoSlug = $0 }
                    )
                )

                Toggle(
                    "Tự động kiểm tra bản mới mỗi 6 giờ",
                    isOn: Binding(
                        get: { updater.autoCheckEnabled },
                        set: { updater.autoCheckEnabled = $0 }
                    )
                )

                HStack {
                    Button(updater.isChecking ? "Đang kiểm tra..." : "Kiểm tra ngay") {
                        Task { await updater.checkForUpdates(userInitiated: true) }
                    }
                    .disabled(updater.isChecking || updater.isInstalling)

                    if let release = updater.availableRelease {
                        Button(updater.isInstalling ? "Đang tải..." : "Cập nhật v\(release.version)") {
                            Task { await updater.installAvailableUpdate() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(updater.isInstalling)
                    }

                    Spacer()

                    if let status = updater.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Quyền hệ thống (macOS Sequoia)") {
                permissionRow(
                    title: "Accessibility (Custom HUD)",
                    granted: PermissionHelper.isAccessibilityGranted,
                    actionTitle: "Cấp quyền",
                    action: {
                        PermissionHelper.promptAccessibility()
                        PermissionHelper.openAccessibilitySettings()
                    }
                )
                permissionRow(
                    title: "Apple Calendar (EventKit)",
                    granted: PermissionHelper.isCalendarGranted,
                    actionTitle: "Mở Cài đặt",
                    action: { PermissionHelper.openCalendarSettings() }
                )
                HStack {
                    Text("Automation (YouTube trên Chrome / Arc / Safari)")
                    Spacer()
                    Button("Mở Cài đặt") {
                        PermissionHelper.openAutomationSettings()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var themesTab: some View {
        Form {
            Section("Chọn Theme (1-Click)") {
                ForEach(themeManager.availableThemes, id: \.id) { theme in
                    HStack {
                        Image(systemName: theme.symbolName)
                            .foregroundStyle(theme.palette.accentColor)
                            .frame(width: 20)
                        Text(theme.displayName)
                        Spacer()
                        if theme.id == themeManager.activeThemeID {
                            Text("Đang dùng")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Button("Áp dụng") {
                                _ = themeManager.selectTheme(id: theme.id)
                            }
                        }
                    }
                }
            }

            Section("Tự động & Tiết kiệm Pin") {
                Toggle(
                    "Tự động đổi theme theo mùa (Noel & Tết Âm Lịch)",
                    isOn: Binding(
                        get: { themeManager.autoSeasonalEnabled },
                        set: { themeManager.autoSeasonalEnabled = $0 }
                    )
                )
                LabeledContent("Trạng thái Power Guard") {
                    Text(themeManager.powerObserver.isEffectFrozen ? "Đang đóng băng hiệu ứng" : "Bình thường")
                        .foregroundStyle(themeManager.powerObserver.isEffectFrozen ? .orange : .green)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var mediaAudioTab: some View {
        Form {
            Section("YouTube & YouTube Music") {
                Text("Để đọc tên bài hát, thời lượng và điều khiển Play/Next chuẩn nhất trên Chrome/Arc/Safari, hãy bật: View → Developer → Allow JavaScript from Apple Events.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Thiết bị đầu ra CoreAudio (\(audioManager.outputDevices.count))") {
                ForEach(audioManager.outputDevices) { device in
                    HStack {
                        Image(systemName: device.symbolName)
                        Text(device.name)
                        Spacer()
                        if device.isDefaultOutput {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var modulesTab: some View {
        Form {
            Section("Bật / Tắt Độc Lập Từng Module") {
                Toggle("File Shelf & AirDrop", isOn: Binding(
                    get: { shelfManager.isEnabled },
                    set: { shelfManager.isEnabled = $0 }
                ))
                Toggle("Custom Volume HUD (CGEventTap)", isOn: Binding(
                    get: { hudManager.isEnabled },
                    set: { hudManager.isEnabled = $0 }
                ))
                Toggle("Chặn Brightness HUD (tắt nếu dùng BetterDisplay)", isOn: Binding(
                    get: { hudManager.interceptBrightnessEnabled },
                    set: { hudManager.interceptBrightnessEnabled = $0 }
                ))
                Toggle("Pomodoro Timer", isOn: Binding(
                    get: { pomodoroManager.isEnabled },
                    set: { pomodoroManager.isEnabled = $0 }
                ))
                Toggle("System Monitor (tải lười CPU/RAM/Mạng)", isOn: Binding(
                    get: { statsManager.isEnabled },
                    set: { statsManager.isEnabled = $0 }
                ))
                Toggle("Pin thiết bị Bluetooth", isOn: Binding(
                    get: { bluetoothManager.isEnabled },
                    set: { bluetoothManager.isEnabled = $0 }
                ))
            }
        }
        .formStyle(.grouped)
    }

    private func permissionRow(
        title: String,
        granted: Bool,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? .green : .orange)
            if !granted {
                Button(actionTitle, action: action)
            }
        }
    }
}
