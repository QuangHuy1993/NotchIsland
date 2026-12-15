# NotchIsland

Ứng dụng Dynamic Island / Notch Utility thuần native cho **macOS Sequoia** (tối ưu cho **MacBook Pro M1 Pro – 120Hz ProMotion**), xây dựng bằng **Swift + SwiftUI + AppKit**.

> **Trạng thái hiện tại:** App chạy được trên notch; thêm **EQ theo tai nghe** (T3 Pro / tai dây, A/B, EQ cả máy opt-in) với gỡ CoreAudio tap trước khi ngủ máy.

---

## 1. Tính năng cốt lõi & Ý tưởng

### Nhóm Chính (Luôn sẵn sàng)
1. **Now Playing + Audio Visualizer:**
   - Hiển thị bài hát đang phát, ảnh bìa, thanh tiến trình và sóng nhạc 60/120fps mượt mà (`Canvas` + `TimelineView`).
   - Hoạt động ổn định trên **macOS Sequoia 15.4+** với **YouTube & YouTube Music** làm trọng tâm (`BrowserMediaProvider` cho Chrome/Arc/Safari/Brave/Edge + PWA, hỗ trợ `mediaSession` & thumbnail `i.ytimg.com`), kèm dự phòng cho Apple Music / Spotify.
2. **Chuyển đổi đầu ra âm thanh nhanh (Quick Audio Output Switcher):**
   - Giao tiếp trực tiếp **CoreAudio HAL** (hoặc `SimplyCoreAudio`), hiển thị danh sách loa/AirPods/tai nghe ngay trong Notch.
   - Bấm 1 lần để chuyển cả Default Output & System Alert Output; hỗ trợ **`Option + Scroll`** trên Notch để chuyển nhanh thiết bị hoặc chỉnh âm lượng.
3. **Ngày Giờ & Lịch Âm Việt Nam + EventKit:**
   - Tính Âm lịch Việt Nam chuẩn múi giờ **GMT+7 (`Asia/Ho_Chi_Minh`)**, hiển thị gọn ngày Dương/Âm và Can Chi khi mở rộng.
   - Đồng bộ sự kiện sắp tới từ Apple Calendar qua `EventKit`.

### Nhóm Tiện ích Mở rộng (Bật/Tắt theo nhu cầu)
4. **Custom HUD thay thế OSD mặc định:** Chặn HUD xám to mặc định bằng `CGEventTap`, hiện thanh progress mảnh ngay dưới tai thỏ khi chỉnh âm lượng/độ sáng.
5. **File Shelf & AirDrop:** Kéo-thả file lên tai thỏ để giữ tạm khi chuyển Spaces và gửi nhanh qua `NSSharingService(named: .sendViaAirDrop)`.
6. **Pin Thiết bị Bluetooth:** Hiện nhanh % pin AirPods / chuột / bàn phím khi kết nối.
7. **System Monitor tối giản:** % CPU, RAM, nhiệt độ, tốc độ mạng (tải lười khi mở).
8. **Pomodoro / Timer nhanh:** Đếm ngược chuẩn theo `targetEndDate` (không sai lệch khi sleep).
9. **EQ theo tai nghe:** Tự nhận Bluetooth UGREEN HiTune T3 Pro và jack External Headphones / EH494, preset riêng, nút A/B trên notch. **EQ cả máy mặc định tắt**; khi bật thì Process Tap được destroy và default output trả về UID tai/loa thật trong `willSleep` (không để aggregate sống qua giấc ngủ).
10. **Seasonal Theme Engine (Giáng Sinh, Tết Âm Lịch...):**
   - Đổi màu nền, bảng màu accent, họa tiết vector (SVG/PDF), sticker Lottie (`.json`) và hiệu ứng tuyết/hoa đào rơi (`Canvas`/`CAEmitterLayer`) đồng bộ theo lịch Dương & Âm lịch VN.
   - Tối ưu tuyệt đối: load lười asset, chỉ chạy hiệu ứng khi Hover/Expanded/Burst, tự động đóng băng 100% khi thu gọn, gập nắp máy/Sleep, khóa màn hình hoặc bật Low Power Mode.

---

## 2. Tham khảo Mã nguồn Mở GitHub đã chắt lọc vào Rules
- **`TheBoredTeam/boring.notch` & `ungive/mediaremote-adapter`:** Kiến trúc Manager tách biệt, bài học xử lý Now Playing trên Sequoia 15.4+, custom HUD, quản lý Swift Concurrency & tránh retain cycle.
- **`Lakr233/NotchDrop`:** Kỹ thuật `NSPanel` (`.nonactivatingPanel`), `collectionBehavior`, dynamic `ignoresMouseEvents`, và File Shelf + AirDrop (`NSSharingService`).
- **`MrKai77/DynamicNotchKit`:** Tính toán tọa độ tai thỏ động qua `NSScreen.auxiliaryTopLeftArea` / `safeAreaInsets` và fallback Floating Pill cho màn hình rời.
- **`duongductrong/NotchKit`:** Morphing `NotchShape` dùng `AnimatablePair` và **Hover Hysteresis** (~150ms delay vào, ~300ms delay ra) chống mở nhầm khi lướt chuột qua menu bar.
- **`rnine/SimplyCoreAudio`:** Mô hình định danh thiết bị âm thanh bằng `UID` và chuyển đổi đồng bộ Default Output + System Output.

---

## 3. Cấu trúc Thư mục

```text
NotchIsland/
├── .agents/
│   └── rules/                                 # Bộ rules bắt buộc cho Antigravity
│       ├── 01-architecture-and-window.md      # SwiftUI+AppKit, NSPanel, ScreenGeometry, Hit-testing
│       ├── 02-sequoia-ui-and-animation.md     # Giao diện Sequoia, NotchShape, 120Hz, Hover Hysteresis
│       ├── 03-media-and-coreaudio.md          # Hybrid NowPlaying (Sequoia 15.4+), CoreAudio Switcher
│       ├── 04-lunar-calendar-and-features.md  # Lịch Âm VN, EventKit, File Shelf, Custom HUD, Monitor
│       ├── 05-concurrency-permissions-build.md# Concurrency, Memory safety, Permissions, SPM & Signing
│       ├── 06-theme-engine-and-power-optimization.md # NotchTheme, Màu nền động, Lottie/Canvas, Power Guard
│       └── 07-clean-code-naming-docs.md       # Clean code, đặt tên file/suffix, DocC & OSLog
├── Sources/
│   ├── App/                                   # AppDelegate, MenuBarController, Settings
│   ├── NotchWindow/                           # NotchPanel (NSPanel), WindowController, Geometry, HitTest
│   ├── UI/
│   │   ├── Shapes/                            # NotchShape (AnimatablePair)
│   │   ├── Components/                        # CompactView, ExpandedView, Visualizer, AudioSwitcherBar
│   │   └── Themes/                            # SequoiaTokens, SpringAnimations, ThemeManager
│   │       └── Packs/                         # DefaultTheme, ChristmasTheme, LunarNewYearTheme...
│   ├── Managers/
│   │   ├── Media/                             # NowPlayingManager & Hybrid Providers
│   │   ├── Audio/                             # AudioDeviceManager, HeadphoneEQ (sleep-safe tap)
│   │   ├── Calendar/                          # LunarCalendarEngine (GMT+7) & EventKitManager
│   │   ├── Shelf/                             # FileShelfManager & AirDropService
│   │   ├── HUD/                               # MediaKeyTapManager (CGEventTap)
│   │   └── System/                            # SystemStats, BluetoothBattery, Pomodoro
│   └── Utilities/                             # Debouncer, PermissionHelper, LaunchAtLogin
├── Resources/                                 # Info.plist (LSUIElement=true), Assets
│   └── Themes/                                # SVG/PDF Vector & Lottie (.json) theo từng ThemeID
├── Tests/                                     # Unit tests (Âm lịch, Geometry, CoreAudio parsing)
└── scripts/                                   # setup_signing_cert.sh, build_app.sh
```

---

## 4. Lộ trình Triển khai Chi tiết
Xem chi tiết từng bước, danh sách file cần tạo và tiêu chí hoàn thành tại [ROADMAP.md](./ROADMAP.md):

1. **Phase 0 & 1 — Nền tảng SPM, Signing & Khung Notch 120Hz** *(Bắt đầu tại đây)*
2. **Phase 2 — CoreAudio Output Switcher** (1-click + `Option + Scroll`)
3. **Phase 3 — Ngày Giờ, Lịch Âm VN (GMT+7) & EventKit**
4. **Phase 4 — Now Playing (YouTube & YouTube Music) + Canvas Visualizer**
5. **Phase 5 — Seasonal Theme Engine & Power Guard**
6. **Phase 6 & 7 — Tiện ích mở rộng, Settings UI & Tối ưu hiệu năng**
