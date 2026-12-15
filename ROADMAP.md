# Roadmap Phát Triển — NotchIsland (macOS Sequoia / M1 Pro)

Tài liệu này chia lộ trình xây dựng **NotchIsland** thành **8 giai đoạn (Phase 0 → Phase 7)** theo nguyên tắc: **dựng khung chạy được ngay trên màn hình → làm từng module độc lập có test → ghép theme & tiện ích → tối ưu & đóng gói**.

> **Bắt đầu làm gì trước?**
> Hãy làm **Phase 0** và **Phase 1** trước tiên. Chỉ cần xong 2 phase này, bạn đã có một app `.app` chạy trên Menu Bar, ký certificate cố định, hiển thị tai thỏ đen mượt mà 120Hz trên MacBook Pro M1 Pro và rê chuột vào là bung ra/thu vào được.

---

## Phase 0: Khởi Tạo Nền Tảng SPM, Signing & Menu Bar Shell

**Mục tiêu:** App chạy được ở chế độ nền (`LSUIElement = true`), có icon trên Menu Bar, log chuẩn `OSLog`, và ký certificate cố định để không mất quyền Accessibility/Automation khi rebuild.

### Việc cần làm

- [x] Tạo `Package.swift` (`swift-tools-version: 6.0`, platform `.macOS(.v15)` hoặc `.v14`, target `NotchIsland` và `NotchIslandTests`).
- [x] Tạo `Resources/Info.plist`:
  - `LSUIElement = true` (ẩn khỏi Dock).
  - Khai báo sẵn `NSAppleEventsUsageDescription`, `NSCalendarsFullAccessUsageDescription`, `NSCalendarsUsageDescription`.
- [x] Tạo `scripts/setup_signing_cert.sh` & `scripts/build_app.sh` (tạo self-signed cert `NotchIsland Dev Cert` và đóng gói `NotchIsland.app`).
- [x] Tạo `Sources/Utilities/AppLogger.swift` (`Logger` subsystem `com.quanghuy.NotchIsland`).
- [x] Tạo `Sources/App/NotchIslandApp.swift`, `AppDelegate.swift`, `AppState.swift`, `MenuBarController.swift` (menu có: Expand/Collapse Notch, Settings, Quit).

### Tiêu chí hoàn thành (Exit Criteria)

- Chạy `./scripts/build_app.sh` ra file `NotchIsland.app` mở lên thấy icon trên Menu Bar, **không** hiện icon trên Dock.

---

## Phase 1: Khung Cửa Sổ Notch, Geometry & Morphing 120Hz

**Mục tiêu:** Tai thỏ phần mềm ôm khít tai thỏ phần cứng trên M1 Pro, fallback Floating Pill trên màn hình rời, bung/thu mượt với Hover Hysteresis và click xuyên qua vùng trống.

### Việc cần làm

- [x] `Sources/NotchWindow/NotchGeometry.swift`:
  - Tính `notchSize` & `notchRect` từ `safeAreaInsets.top`, `auxiliaryTopLeftArea`, `auxiliaryTopRightArea`.
  - Hỗ trợ fallback Floating Pill khi `safeAreaInsets.top == 0`.
- [x] `Sources/NotchWindow/NotchPanel.swift`:
  - Subclass `NSPanel` với `styleMask: [.borderless, .nonactivatingPanel]`.
  - `level = .mainMenu + 3`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`.
  - Quản lý `ignoresMouseEvents` / `hitTest` chính xác theo vùng `NotchShape` đang hiển thị.
- [x] `Sources/NotchWindow/NotchWindowController.swift`:
  - Lắng nghe `NSApplication.didChangeScreenParametersNotification` để cập nhật lại tọa độ khi cắm/rút màn hình rời.
- [x] `Sources/UI/Shapes/NotchShape.swift`:
  - Conform `Animatable` dùng `AnimatablePair` cho `topCornerRadius`, `bottomCornerRadius`, `topInset`.
- [x] `Sources/Utilities/Debouncer.swift`, `Sources/UI/Themes/SequoiaAnimations.swift` & `Sources/UI/Components/NotchContainerView.swift`:
  - Cài **Hover Hysteresis** (~150ms vào mới mở, ~300ms ra mới thu, click mở ngay).
  - Spring animation `.spring(response: 0.36, dampingFraction: 0.78)` + nền đen `#000000` (Compact) và `continuous` corner radius (Expanded).
- [x] `Tests/Phase1Tests.swift`: Unit test tính tọa độ cho màn hình có notch, notchless và các edge cases.

### Tiêu chí hoàn thành (Exit Criteria)

- Rê chuột qua menu bar nhanh không bị mở nhầm; dừng chuột trên tai thỏ ~0.15s thì nở ra mượt 120Hz; click vào vùng trong suốt bên cạnh vẫn bấm được nút trên Menu Bar / app phía sau; không làm mất focus app đang gõ.

---

## Phase 2: Chuyển Đổi Đầu Ra Âm Thanh Nhanh (`CoreAudio`)

**Mục tiêu:** Bấm 1 phát (hoặc `Option + Scroll`) ngay tại Notch để chuyển đổi giữa Loa MacBook, AirPods, Tai nghe, Loa màn hình mà không cần mở Control Center.

### Việc cần làm

- [x] `Sources/Managers/Audio/AudioDevice.swift`: Model lưu `id: AudioDeviceID`, `uid: String`, `name: String`, `transportType` (Built-in / Bluetooth / USB / DisplayPort), `isDefaultOutput`.
- [x] `Sources/Managers/Audio/AudioHardwareBackend.swift` & `AudioDeviceManager.swift`:
  - Quét `kAudioHardwarePropertyDevices` lọc thiết bị có output channels (`kAudioDevicePropertyStreamConfiguration`).
  - Định danh bền vững bằng `kAudioDevicePropertyDeviceUID`.
  - Hàm `selectDevice(uid:)` cập nhật đồng thời `kAudioHardwarePropertyDefaultOutputDevice` và `kAudioHardwarePropertyDefaultSystemOutputDevice`.
  - Đăng ký `AudioObjectAddPropertyListenerBlock` với `[weak self]` để tự refresh khi kết nối/ngắt AirPods.
- [x] `Sources/UI/Components/AudioSwitcherBar.swift`:
  - Hàng icon gọn gàng trong Notch Expanded + highlight thiết bị đang chọn.
  - Hỗ trợ `Option + Scroll` trên vùng Notch để chuyển thiết bị / chỉnh âm lượng.
- [x] `Tests/Phase2Tests.swift`: Test mapping `transportType` → SF Symbol icon, switch/error/wrap-around & live CoreAudio read-only smoke test.

### Tiêu chí hoàn thành (Exit Criteria)

- Kết nối AirPods tự hiện icon AirPods trong Notch; bấm 1 lần chuyển âm thanh ngay lập tức và đồng bộ trạng thái với Control Center của macOS.

---

## Phase 3: Ngày Giờ, Lịch Âm Việt Nam & EventKit

**Mục tiêu:** Hiển thị ngày giờ hiện đại, Âm lịch Việt Nam chuẩn GMT+7 (`Asia/Ho_Chi_Minh`) và lịch họp sắp tới từ Apple Calendar.

### Việc cần làm

- [x] `Sources/Managers/Calendar/LunarDate.swift`: Model ngày/tháng/năm Âm lịch, cờ `isLeapMonth`, Can Chi (ngày/tháng/năm), đánh dấu Rằm / Mùng 1 / Lễ Tết.
- [x] `Sources/Managers/Calendar/LunarCalendarEngine.swift`:
  - Cài đặt thuật toán tính Âm lịch Việt Nam chuẩn múi giờ **UTC+7** (Hồ Ngọc Đức).
- [x] `Sources/Managers/Calendar/CalendarEventItem.swift` & `EventKitManager.swift`:
  - Xin quyền `EKEventStore.requestFullAccessToEvents()`.
  - Truy vấn sự kiện trong 24h tới, tự refresh qua `EKEventStoreChanged` & `NSCalendarDayChanged`.
- [x] `Sources/UI/Components/CalendarTabView.swift` & hiển thị Compact (ví dụ `13:38 · 01/11 ÂL` với `.contentTransition(.numericText())`).
- [x] `Tests/Phase3Tests.swift`: Kiểm chứng các mốc Tết Nguyên Đán, Trung Thu, tháng nhuận 2025, ranh giới múi giờ GMT+7 và EventKit denied/granted.

### Tiêu chí hoàn thành (Exit Criteria)

- `swift test` pass 100% các mốc Âm lịch VN; Notch hiển thị đúng ngày Dương + Âm và sự kiện lịch trong ngày.

---

## Phase 4: Now Playing (YouTube & YouTube Music) + Visualizer

**Mục tiêu:** Xem bài hát, ảnh bìa, thanh tiến trình và điều khiển nhạc từ **YouTube / YouTube Music** ổn định trên macOS Sequoia 15.4+.

### Việc cần làm

- [x] `Sources/Managers/Media/MediaTrack.swift` & `MediaProvider.swift` (protocol).
- [x] `Sources/Managers/Media/BrowserMediaProvider.swift` & `AppleScriptRunner.swift`:
  - Chỉ query trình duyệt đang chạy (`Chrome`, `Arc`, `Safari`, `Brave`, `Edge`).
  - _Chế độ Đầy đủ:_ `NSAppleScript` thực thi JS đọc `navigator.mediaSession.metadata`, `<video>.paused`, `currentTime`, `duration` và điều khiển Play/Pause/Next/Prev.
  - _Chế độ Nhẹ Fallback:_ Đọc `title` + `URL` tab `youtube.com/watch` / `music.youtube.com`, lấy thumbnail `i.ytimg.com/vi/<videoID>/hqdefault.jpg` và điều khiển qua Media Key (`CGEvent`).
  - Cache ảnh bìa bằng `ArtworkCache` (`NSCache`, tối đa 20 ảnh theo URL), Smart Polling (3s khi rảnh, 4s sync khi đang phát).
- [x] `Sources/Managers/Media/AppleSpotifyFallbackProvider.swift` (tầng phụ `NSDistributedNotificationCenter` + AppleScript).
- [x] `Sources/Managers/Media/NowPlayingManager.swift`: Điều phối các provider trên `@MainActor`, xử lý AppleScript trên background serial actor (không block UI).
- [x] `Sources/UI/Components/AudioVisualizerView.swift`: Vẽ bằng `Canvas` + `TimelineView` (tự `paused: true` khi tạm dừng nhạc).
- [x] `Sources/UI/Components/MusicTabView.swift` & Compact Music Pill (hiện ảnh bìa + sóng nhạc bên tai trái).

### Tiêu chí hoàn thành (Exit Criteria)

- Mở YouTube hoặc YouTube Music trên trình duyệt → tai thỏ hiện tên bài, ảnh bìa nét, sóng nhạc chạy mượt; bấm Pause/Next ngay trên tai thỏ hoạt động tức thì; tắt tab nhạc là CPU về ~0%.

---

## Phase 5: Theme Engine Theo Mùa & Power Guard

**Mục tiêu:** Đổi màu nền + họa tiết trang trí theo mùa (Noel, Tết Âm lịch...), hiệu ứng rơi tràn nhẹ dưới tai thỏ vẫn click xuyên qua được, và tự đóng băng 100% khi gập máy/Sleep/Low Power.

### Việc cần làm

- [x] `Sources/UI/Themes/NotchTheme.swift`: Protocol (`palette` đổi màu nền & accent, `compactAssets`, `expandedLottieAsset`, `particleConfig`, `autoSchedule`).
- [x] `Sources/UI/Themes/PowerStateObserver.swift`: Lắng nghe `willSleepNotification`, `screensDidSleepNotification`, `com.apple.screenIsLocked`, `NSProcessInfoPowerStateDidChange`, và trạng thái app Fullscreen → đặt `isEffectFrozen = true`.
- [x] `Sources/UI/Themes/ThemeAssetCache.swift` & `ThemeManager.swift`: Load lười asset của duy nhất `activeTheme`, giải phóng cache khi đổi theme; gợi ý/đổi theme theo lịch Dương (Noel) & Âm lịch VN (Tết); 1-click chọn theme ngay trên Notch & Menu Bar.
- [x] `Sources/UI/Themes/ParticleEffectView.swift`, `FestiveBorderLightsView.swift` & `Sources/NotchWindow/EffectOverlayPanel.swift`:
  - Vẽ tối đa 22 hạt bằng **1 `Canvas`** (`TimelineView` khóa 30fps).
  - Vùng tràn 86–90pt dưới mép Notch **bắt buộc `ignoresMouseEvents = true`**.
  - Chỉ chạy khi Hover / Expanded / Burst Event (4s), Idle là `pause()`.
- [x] Tạo các gói theme trong `Sources/UI/Themes/Packs/` (`DefaultTheme.swift`, `ChristmasTheme.swift`, `LunarNewYearTheme.swift`) kèm asset SVG/Vector PDF & Lottie `.json` (`lottie-spm` 4.6.1) trong `Resources/Themes/`.

### Tiêu chí hoàn thành (Exit Criteria)

- Đổi theme đổi cả màu nền & họa tiết sắc nét; tuyết/hoa rơi không chặn click app phía dưới; gập nắp máy hoặc bật Low Power Mode thì toàn bộ animation dừng hoàn toàn.

---

## Phase 6: Tiện Ích Mở Rộng (File Shelf, Custom HUD, Monitor, Pomodoro)

**Mục tiêu:** Biến tai thỏ thành trợ lý đa năng thực thụ nhưng vẫn có công tắc bật/tắt độc lập từng module.

### Việc cần làm

- [x] **File Shelf + AirDrop (`Sources/Managers/Shelf/` + `FileShelfView.swift`):** Kéo file lên Notch để giữ tạm (`Application Support/NotchIsland/Shelf/`), tự dọn file hết hạn 24h, kéo thả ra app khác hoặc gửi nhanh qua `NSSharingService(named: .sendViaAirDrop)`.
- [x] **Custom HUD (`Sources/Managers/HUD/` + `CustomHUDView.swift`):** `CGEventTapCreate` bắt phím Volume / Brightness / Backlight thay thế HUD mặc định (tuân thủ `passUnretained` tránh memory leak, có toggle tắt Brightness riêng cho BetterDisplay).
- [x] **Pomodoro / Timer (`Sources/Managers/System/PomodoroManager.swift`):** Đếm ngược theo `targetEndDate: Date` (chuẩn xác qua Sleep/Wake).
- [x] **Bluetooth Battery & System Monitor (`Sources/Managers/System/` + `UtilitiesTabView.swift`):** Tải lười (chỉ đọc CPU/RAM/Network khi tab Tiện ích đang mở, Bluetooth đọc qua IORegistry).

### Tiêu chí hoàn thành (Exit Criteria)

- Mỗi module bật/tắt độc lập được; không leak RAM khi chạy `CGEventTap` lâu dài.

---

## Phase 7: Settings UI, Launch at Login & Tối Ưu Phát Hành

**Mục tiêu:** Giao diện cài đặt trực quan, quản lý quyền rõ ràng, đo hiệu năng thực tế trên M1 Pro.

### Việc cần làm

- [x] `Sources/Utilities/PermissionHelper.swift`: Kiểm tra & nút mở nhanh Settings cho Accessibility, Automation, Calendar.
- [x] `Sources/Utilities/LaunchAtLoginManager.swift`: Dùng `SMAppService.mainApp` (kèm `LaunchAtLoginBackend` để unit test).
- [x] `Sources/App/SettingsView.swift` & `SettingsWindowController.swift`: Tab Chung (Launch at Login + Quyền), Giao diện (1-click Noel/Tết + Auto-Seasonal), Nhạc & Loa, Tiện ích (bật/tắt độc lập từng module).
- [x] Tạo `scripts/dev_run.sh` (bản Dev Preview Debug nhanh có `Info.plist` + `Themes` + `codesign` để xem trước khi đóng gói Release).
- [x] Chạy toàn bộ `swift test` (34/34 tests pass, 0 warning) và sẵn sàng đóng gói `./scripts/build_app.sh`.

---

## Phase EQ: Headphone EQ sleep-safe

- [x] Profile T3 Pro / tai dây, match theo UID + tên, Settings **Nhạc & Loa** + toggle Tiện ích.
- [x] A/B in-app (`AVAudioUnitEQ`, tone sinh trong RAM).
- [x] EQ cả máy opt-in (Process Tap); `willSleep` restore UID rồi destroy tap; wake delay 1s; 3 lần fail thì tắt.
- [x] `Tests/PhaseEQTests.swift` — matcher, clamp, restore-before-destroy, teardown idempotent.
