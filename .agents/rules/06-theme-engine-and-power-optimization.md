---
trigger: always_on
---
# Rule 06: Hệ Thống Theme Trang Trí Theo Mùa & Tối Ưu Pin/CPU/GPU Tuyệt Đối

Quy tắc bắt buộc khi thiết kế và triển khai **Theme Engine** (Giáng Sinh, Tết Âm lịch, Trung Thu, Default Sequoia...) cho **NotchIsland**. Mục tiêu tối thượng: **đẹp, sắc nét chuẩn Retina XDR, đổi màu nền đồng bộ theo theme, nhưng CPU ~0% khi rảnh và dừng 100% khi ngủ/gập máy.**

---

## 1. Kiến trúc `NotchTheme` Protocol & Load Lười (Lazy Loading)
- Toàn bộ theme quản lý tập trung tại `Sources/UI/Themes/ThemeManager.swift` và tách từng gói vào `Sources/UI/Themes/Packs/` (tài nguyên đặt tại `Resources/Themes/<ThemeID>/`).
- Mọi theme phải tuân theo protocol **`NotchTheme`**:
  - `id: String`, `displayName: String`
  - **Màu sắc & Màu nền động theo Theme:**
    - `accentColor: Color`, `secondaryAccent: Color` (ví dụ: Noel = Đỏ `#E53935` + Xanh thông `#2E7D32`; Tết = Đỏ son `#C62828` + Vàng mai `#FFB300`).
    - `compactBackground: Color` (mặc định `#000000` để hòa vào tai thỏ vật lý; chỉ pha tint siêu nhẹ ở viền/glow khi bật chế độ trang trí).
    - `expandedBackgroundStyle`: Màu nền khi mở rộng **đổi đồng bộ theo theme** (Gradient sâu pha tint màu theme hoặc `NSVisualEffectView` phủ tint, kèm viền `borderGlowColor` tinh tế). Bắt buộc giữ độ tương phản chữ/icon đạt chuẩn dễ đọc trên mọi nền.
  - `compactDecoration`: Lớp trang trí Mức 1 ở trạng thái thu gọn (chỉ ảnh tĩnh Vector hoặc ẩn cho tới khi hover).
  - `expandedDecoration`: Lớp trang trí & sticker Lottie khi mở rộng.
  - `particleConfig: ThemeParticleConfig?`: Cấu hình hạt rơi (tuyết, hoa đào/hoa mai, kim tuyến) — `nil` với theme tối giản.
  - `autoSchedule: ThemeSchedule?`: Kết nối `CalendarManager` (Dương lịch cho Noel 20–26/12; Âm lịch VN GMT+7 cho Tết 23 tháng Chạp – Mùng 5 Tết) để gợi ý hoặc tự đổi nếu user bật Auto-Seasonal.
- **Load Lười & Giải phóng RAM (Bắt buộc):**
  - `ThemeManager` chỉ giữ danh sách metadata nhẹ khi khởi động.
  - Chỉ load asset SVG/PDF và parse Lottie JSON của **duy nhất `activeTheme`**.
  - Khi đổi sang theme khác hoặc quay về Default, **hủy tham chiếu và giải phóng cache của theme cũ ngay lập tức** (`loadedAssets.removeAll()`), không giữ nhiều Lottie composition trong RAM.

---

## 2. Tách Tuyệt Đối Trạng Thái Idle vs Hover/Active (Chống Rối Mắt & Hao Pin)
- **Trạng thái Thu gọn (Idle / Compact):**
  - **Cấm** chạy particle rơi (tuyết/hoa) hoặc Lottie phức tạp liên tục 24/7 khi đang Idle.
  - Chỉ hiển thị họa tiết vector tĩnh cực gọn (mũ ông già Noel đậu góc tai thỏ, cành đào mini, đèn lồng tĩnh) hoặc đèn nhấp nháy siêu chậm (interval >= 1.5–2.0s) — và có tùy chọn **"Chỉ hiện trang trí khi rê chuột lại gần"**.
- **Trạng thái Hoạt động (Hover / Expanded / Burst Event):**
  - Chỉ kích hoạt **Lottie animation** và **Particle rơi** khi:
    1. Con trỏ đang **Hover** hoặc tai thỏ đang **Expanded**; HOẶC
    2. Có **Burst Event ngắn (3–5 giây)** rồi tự động `pause` (ví dụ: vừa chuyển bài hát mới, vừa kết nối AirPods, hoặc đúng thời khắc Giao thừa / Mùng 1 Tết).
  - Ngay khi tai thỏ thu gọn về Idle -> **lập tức gọi `pause()` toàn bộ Lottie & dừng `TimelineView` / `CAEmitterLayer`**.

---

## 3. Auto-Pause Thông Minh Theo Trạng Thái Nguồn & Nắp Máy (Power Guard)
`ThemeManager` (hoặc `PowerStateObserver`) bắt buộc lắng nghe đồng bộ các notification hệ thống (dùng `[weak self]`) và đặt cờ **`isEffectFrozen = true`** ngay lập tức trong các tình huống sau:

1. **Gập nắp máy (Clamshell) / Sleep / Tắt màn hình:**
   - Lắng nghe `NSWorkspace.willSleepNotification` và `NSWorkspace.screensDidSleepNotification` -> **Đóng băng 100%** mọi animation, timer, `TimelineView`, `CAEmitterLayer` (`speed = 0`, `birthRate = 0`) và Lottie (`pause()`).
   - Chỉ khôi phục khi nhận `NSWorkspace.didWakeNotification` / `NSWorkspace.screensDidWakeNotification` (và chỉ chạy lại nếu đang hover/expanded).
2. **Khóa màn hình / Screen Saver:**
   - Lắng nghe `DistributedNotificationCenter` (`com.apple.screenIsLocked`, `com.apple.screensaver.didstart`) -> Pause toàn bộ hiệu ứng; chỉ mở khóa lại khi nhận `com.apple.screenIsUnlocked` / `com.apple.screensaver.didstop`.
3. **Chế độ Tiết Kiệm Pin (Low Power Mode):**
   - Lắng nghe `Notification.Name.NSProcessInfoPowerStateDidChange` và kiểm tra `ProcessInfo.processInfo.isLowPowerModeEnabled`. Khi bật Low Power Mode -> tắt toàn bộ Lottie & Particle, chỉ giữ lại màu nền theme + icon vector tĩnh.
4. **App Fullscreen (Xem phim / Game):**
   - Khi ứng dụng foreground đang chạy Fullscreen -> tự động đóng băng hiệu ứng trang trí để nhường 100% GPU và không gây xao nhãng.

---

## 4. Hai Cấp Độ Trang Trí & Quy Tắc Click-Through (`ignoresMouseEvents`)
- **Mức 1 — Trang trí bám quanh/trong `NotchShape` (Dễ & Nhẹ nhất):**
  - Gắn bằng SwiftUI `.overlay` / `.background` trực tiếp lên `NotchShape` (mũ Noel đậu góc trên, dây đèn quanh viền, cành mai/đào rủ mép, 2 đèn lồng 2 bên).
  - Bắt buộc đặt `.allowsHitTesting(false)` cho các lớp trang trí này để không làm sai lệch vùng bấm của nút nhạc / chuyển loa.
- **Mức 2 — Hiệu ứng rơi tràn xuống ngoài tai thỏ (60–100pt dưới mép Notch):**
  - Cho phép tuyết rơi hoặc cánh hoa đào bay tràn xuống dưới mép dưới tai thỏ khoảng `60–100pt` khi đang Hover/Expanded/Burst.
  - **Quy tắc sống còn về Hit-Testing:**
    - Nếu mở rộng `NSPanel` (hoặc dùng một `EffectOverlayPanel` tách riêng phía dưới) để chứa vùng rơi 60–100pt, **bắt buộc** phần diện tích ngoài `NotchShape` thực tế phải **cho chuột xuyên qua hoàn toàn** (`ignoresMouseEvents = true` trên `EffectOverlayPanel`, hoặc override `NSView.hitTest(_:)` trả về `nil` cho mọi điểm nằm ngoài path `NotchShape` đang hiển thị).
    - Tuyệt đối không để bông tuyết hay cánh hoa rơi chặn click vào thanh địa chỉ trình duyệt, tab bar hay thanh công cụ app nằm sát phía trên màn hình.

---

## 5. Chuẩn Định Dạng Asset Tải Về & Kỹ Thuật Render Hiệu Năng Cao
Khi đưa thiết kế tải từ Figma, LottieFiles, IconScout, Flaticon, Freepik vào `Resources/Themes/`:

1. **Icon & Họa tiết tĩnh (Mũ Noel, cành đào, câu đối, bánh chưng, tuần lộc):**
   - **Bắt buộc** dùng **SVG hoặc PDF Vector** (kích hoạt vector preservation trong asset/loader). Không dùng PNG độ phân giải thấp khiến bị mờ trên Retina XDR, cũng không dùng PNG kích thước quá lớn gây tốn RAM.
2. **Sticker / Icon chuyển động (Đèn lồng đung đưa, pháo hoa, ông già Noel vẫy tay):**
   - **Bắt buộc** dùng **Lottie (`.json`)** thông qua package **`lottie-ios`** (hỗ trợ native macOS).
   - Giới hạn file Lottie gọn nhẹ (tối ưu bỏ layer thừa, ưu tiên vector thuần trong JSON thay vì ảnh bitmap nhúng base64), cấu hình `backgroundBehavior = .pauseAndRestore`.
   - **CẤM dùng GIF, APNG dung lượng lớn, hoặc video MP4/WebM** làm trang trí vì tốn CPU/RAM giải mã từng frame raster và dễ bị viền răng cưa trên nền đen `#000000`.
3. **Hiệu ứng hạt (Tuyết rơi, hoa đào/mai, kim tuyến):**
   - **CẤM tuyệt đối** tạo nhiều hạt bằng SwiftUI `ForEach` sinh hàng chục `View`/`Image` (gây diffing layout liên tục ở 60–120Hz).
   - Phải chọn một trong hai cách chuẩn sau:
     - **Cách A — 1 `SwiftUI Canvas` duy nhất:** Kết hợp `TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isEffectPaused))` vẽ tối đa **15–25 hạt** (chốt trần **30–60fps** là đủ mượt cho hạt rơi nền, tiết kiệm mạnh GPU so với 120fps).
     - **Cách B — `CAEmitterLayer` (Core Animation GPU):** Bọc trong `NSViewRepresentable`, giữ `emitterCells` tối đa **15–25 hạt** đồng thời, set `layer.speed = 0` và `birthRate = 0` ngay khi pause.
