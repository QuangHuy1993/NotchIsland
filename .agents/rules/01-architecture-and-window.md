---
trigger: always_on
---
# Rule 01: Kiến Trúc Tổng Thể & Quản Lý Cửa Sổ Notch (Swift + SwiftUI + AppKit)

Mọi thay đổi kiến trúc hoặc tạo file mới trong dự án **NotchIsland** (macOS Sequoia / Apple Silicon) bắt buộc tuân thủ các quy tắc dưới đây.

## 1. Công nghệ & Tách lớp (Clean Separation)
- **Tech Stack:** Native 100% bằng **Swift + SwiftUI + AppKit** (Swift Package Manager `Package.swift`). Tuyệt đối không dùng Electron, Tauri hay WebView cho lớp giao diện Notch.
- **Chế độ App:** Chạy dạng Menu Bar / Agent App (`LSUIElement = true` trong `Info.plist`), không hiện icon trên Dock.
- **Cấu trúc thư mục bắt buộc:**
  - `Sources/App/`: Vòng đời app (`AppDelegate`), Menu Bar icon, Settings window.
  - `Sources/NotchWindow/`: `NSPanel`, `NotchWindowController`, tính toán `ScreenGeometry`, `HitTesting`.
  - `Sources/UI/`: Chỉ chứa SwiftUI Views, `Shapes/`, `Components/`, `Themes/`. **Không** gọi trực tiếp `CoreAudio`, `NSAppleScript`, `CGEventTap` hay `EKEventStore` trong View.
  - `Sources/Managers/`: Các lớp nghiệp vụ độc lập (`Media/`, `Audio/`, `Calendar/`, `Shelf/`, `HUD/`, `System/`), giao tiếp với UI thông qua `@Observable` / `ObservableObject` trên `@MainActor`.
  - `Sources/Utilities/`: Helper dùng chung (`Debouncer`, `PermissionHelper`, `LaunchAtLogin`).

## 2. Cấu hình `NSPanel` cho Notch Overlay (Chắt lọc từ `DynamicNotchKit` & `NotchDrop`)
- Phải sử dụng **`NSPanel`** (subclass của `NSWindow`) thay vì `NSWindow` thường với `styleMask: [.borderless, .nonactivatingPanel]` để người dùng bấm vào tai thỏ (đổi bài, chuyển loa) **không làm mất focus** của app đang làm việc.
- Cấu hình hiển thị trong suốt & nổi trên thanh menu:
  - `isOpaque = false`
  - `backgroundColor = .clear`
  - `hasShadow = false` (tự render shadow có kiểm soát bằng SwiftUI khi ở trạng thái mở rộng).
  - `level = .mainMenu + 3` (hoặc `.statusBar + 1` để đè lên menu bar).
  - `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]` để hiển thị xuyên các Desktop Spaces và giữ ổn định khi có app Fullscreen (cung cấp tùy chọn ẩn notch khi app fullscreen đang chạy toàn màn hình nếu người dùng muốn).

## 3. Tọa độ Màn Hình & Fallback Màn Hình Rời
- **Không hardcode kích thước tai thỏ.** Phải tính động từ `NSScreen`:
  - Kiểm tra `screen.safeAreaInsets.top > 0` để xác định màn hình có tai thỏ vật lý.
  - Dùng `auxiliaryTopLeftArea` và `auxiliaryTopRightArea` (`frame.width - (leftWidth + rightWidth)`) để lấy đúng chiều rộng & chiều cao phần khuyết của MacBook Pro.
- **Notchless Fallback:** Với màn hình rời không có tai thỏ (`safeAreaInsets.top == 0`), tự động chuyển sang chế độ **Floating Pill** neo sát mép trên giữa màn hình.
- Lắng nghe `NSApplication.didChangeScreenParametersNotification` để cập nhật lại geometry ngay khi cắm/rút màn hình hoặc đổi độ phân giải.

## 4. Hit-Testing & Click-Through (`ignoresMouseEvents`)
- Vùng cửa sổ trong suốt bao quanh Notch **tuyệt đối không được chặn chuột** xuống Menu Bar hoặc cửa sổ app phía dưới.
- Phải kiểm soát động `ignoresMouseEvents` hoặc override `hitTest` sao cho khi thu gọn chỉ nhận sự kiện chuột trong đúng bounding rect của pill/tai thỏ, và mở rộng vùng nhận chuột khi ở trạng thái Expanded hoặc khi đang kéo file vào vùng đỉnh màn hình.
