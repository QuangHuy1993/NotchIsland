---
trigger: always_on
---
# Rule 02: Giao Diện macOS Sequoia, Morphing Shape & Tối Ưu Animation 120Hz

Mọi thiết kế UI và chuyển động của **NotchIsland** phải đồng bộ với ngôn ngữ thiết kế của **macOS Sequoia** và tận dụng tối đa màn hình **Liquid Retina XDR 120Hz ProMotion** trên MacBook Pro M1 Pro.

## 1. Thẩm mỹ & Bảng màu chuẩn Sequoia
- **Trạng thái Thu gọn (Compact / Idle):**
  - Sử dụng nền đen tuyệt đối `#000000` (`Color.black`) để phần mở rộng 2 bên tai thỏ hòa liền mạch 100% với phần cứng camera housing, không lộ đường viền phân tách.
  - Chỉ hiển thị thông tin siêu tối giản bên trái/phải tai thỏ (ví dụ: artwork mini + sóng nhạc, hoặc giờ/ngày âm rút gọn, hoặc đếm ngược timer).
- **Trạng thái Mở rộng (Expanded):**
  - Dùng bo góc kiểu `RoundedCornerStyle.continuous` (squircle đặc trưng Apple) ở các góc dưới; khi ở màn hình không tai thỏ (Floating Pill) thì bo continuous cả 4 góc.
  - Viền mảnh tinh tế `.white.opacity(0.12)` và bóng đổ mềm chỉ kích hoạt khi mở rộng.
  - Hỗ trợ tùy chọn nền đen OLED sâu (`#000000`), hiệu ứng kính mờ Sequoia (`NSVisualEffectView` với material `.hudWindow` / `.popover`), hoặc **đổi màu nền/tint đồng bộ theo `activeTheme`** (chi tiết xem Rule 06: `06-theme-engine-and-power-optimization.md`).

## 2. Morphing `NotchShape` (Chắt lọc từ `NotchKit` & `DynamicNotchKit`)
- Xây dựng một `NotchShape: Shape` dùng chung cho cả Compact và Expanded để hiệu ứng biến hình (morphing) không bị giật khung hình:
  - Conform `Animatable` sử dụng `AnimatablePair` cho ít nhất các tham số: `topCornerRadius`, `bottomCornerRadius`, `notchWidth`, `notchHeight`.
  - Vẽ đường cong vai trên (`topCornerRadius`) nối mượt với cạnh trên màn hình bằng `addQuadCurve` / `addCurve` để mô phỏng đúng tai thỏ tự nhiên của Apple.
  - Mọi chuyển đổi nội dung bên trong dùng `matchedGeometryEffect` hoặc `transition(.blurReplace)` / `.opacity.combined(with: .scale(scale: 0.94))` để đồng bộ với hình dáng đang nở ra.

## 3. Kỹ Thuật Animation Chuẩn Sequoia & Chắt Lọc Từ GitHub
*(Tham khảo thực chiến từ `boring.notch`, `DynamicNotchKit`, `NotchKit`, `DynamicNotch` — ưu tiên dùng API native của macOS 15 Sequoia thay vì cài thêm thư viện animation bên ngoài)*:
- **Single-Shape Morphing (`NotchKit`):** Luôn biến hình trên **1 `NotchShape` duy nhất** thay vì cross-fade 2 view tách biệt, loại bỏ hoàn toàn hiện tượng giật khung khi chuyển Compact ↔ Expanded.
- **Spring Physics & Rapid State Transitions (`DynamicNotchKit`):** Dùng `.spring(response: 0.36, dampingFraction: 0.78)` cho đóng/mở chính và `.interactiveSpring(response: 0.25, dampingFraction: 0.82)` cho kéo/cuộn. Hỗ trợ chuyển thẳng giữa các trạng thái (ví dụ: Compact Music ↔ Expanded Audio Switcher ↔ HUD) không bị nháy ẩn/hiện trung gian.
- **Native Micro-Animations (macOS 14/15+):**
  - **Số & Thời gian:** Dùng `.contentTransition(.numericText())` cho đồng hồ, lịch âm, đếm ngược Pomodoro, % pin và thời gian bài hát.
  - **Icon:** Dùng SF Symbols kết hợp `.symbolEffect(.bounce)` / `.symbolEffect(.variableColor)` / `.symbolEffect(.pulse)` cho trạng thái phát nhạc, AirPods, mic, loa.
  - **Nền sống động & Ambient Glow (`MeshGradient` + `boring.notch`):** Tận dụng `MeshGradient` (macOS 15 Sequoia) hoặc trích màu chủ đạo từ ảnh bìa bài hát để tạo lớp glow mờ tinh tế khi Expanded (nếu không đang dùng Seasonal Theme có màu nền riêng) — bắt buộc tuân thủ Auto-Pause ở Rule 06.
  - **Cử chỉ Trackpad (`DynamicNotch`):** Hỗ trợ vuốt ngang trackpad / `Option + Scroll` để chuyển nhanh giữa các tab/chế độ (Nhạc ↔ Lịch & Âm lịch ↔ Chuyển Loa).
- **Hover Hysteresis & Debounce (Bài học từ `NotchKit` & `boring.notch`):**
  - Khi rê chuột vào vùng tai thỏ: **bắt buộc có độ trễ ~150ms** (`debounce`) trước khi mở rộng, tránh mở nhầm khi người dùng chỉ lướt chuột ngang qua thanh menu bar.
  - Khi đưa chuột ra ngoài: giữ độ trễ **~250–350ms** trước khi thu gọn, trừ khi:
    - Người dùng đang kéo-thả file (Drag session active).
    - Đang mở menu chọn thiết bị âm thanh hoặc đang giữ tương tác bên trong.
  - Click trực tiếp vào tai thỏ khi thu gọn sẽ mở rộng tức thì (bỏ qua hover delay).

## 4. Tối ưu 120Hz ProMotion & Tiết kiệm Pin
- **Audio Visualizer:** Bắt buộc vẽ bằng SwiftUI `Canvas` kết hợp `TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying))` — tự động **dừng render (`paused: true`)** khi nhạc tạm dừng hoặc khi không hiển thị để CPU ~0%.
- **Idle Footprint:** Khi không có nhạc, không mở rộng và không có timer chạy, app không được chạy bất kỳ animation loop hay timer 60/120fps nào.
- Hạn chế dùng nhiều lớp `.blur()` chồng chéo trên SwiftUI view thay đổi kích thước liên tục; ưu tiên `.drawingGroup()` khi cần render đồ họa phức tạp.
