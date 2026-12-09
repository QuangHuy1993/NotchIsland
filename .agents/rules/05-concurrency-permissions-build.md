---
trigger: always_on
---
# Rule 05: Concurrency, Quản Lý Bộ Nhớ, Quyền Hệ Thống & Quy Trình Build

Quy tắc đảm bảo **NotchIsland** đạt chuẩn ổn định như app hệ thống (RAM < 60MB, CPU ~0% khi rảnh, không rò rỉ bộ nhớ, không mất quyền mỗi lần build lại).

## 1. Swift Concurrency & Chống Retain Cycle (Bài học từ `boring.notch`)
- Toàn bộ SwiftUI Views, ViewModels và `NotchWindowController` phải chạy trên `@MainActor`.
- Dùng `async/await` và `Task` có kiểm soát vòng đời (`store` và `cancel()` các `Task` đang chạy trong `deinit` hoặc khi thay đổi state).
- **Cấm** dùng `DispatchSemaphore.wait()` trên main thread hoặc chặn các luồng Swift Concurrency cooperative pool khi gọi AppleScript / Shell / I/O — luôn đẩy tác vụ `NSAppleScript` ra serial background actor/queue riêng nếu có nguy cơ block.
- Mọi closure đăng ký với `NotificationCenter`, `NSDistributedNotificationCenter`, `Timer`, `AudioObjectAddPropertyListenerBlock` hoặc `NSEvent.addGlobalMonitorForEvents` **bắt buộc dùng `[weak self]`** và phải được hủy đăng ký (`removeObserver` / `removeMonitor`) sạch sẽ khi tắt module hoặc `deinit`.

## 2. Quyền Hệ Thống & Tương Thích macOS Sequoia
- Khai báo đầy đủ mô tả quyền trong `Resources/Info.plist`:
  - `LSUIElement = true` (ẩn icon Dock).
  - `NSCalendarsFullAccessUsageDescription` & `NSCalendarsUsageDescription` (đọc sự kiện `EventKit`).
  - `NSAppleEventsUsageDescription` (đọc thông tin bài hát từ Spotify, Apple Music, trình duyệt).
- **Không bật App Sandbox** nếu dự án sử dụng `CGEventTap` (Custom HUD), chuyển thiết bị hệ thống CoreAudio và AppleScript điều khiển đa ứng dụng; thay vào đó kiểm tra quyền rõ ràng qua `PermissionHelper`:
  - Quyền **Accessibility** (`AXIsProcessTrustedWithOptions`) cho Custom HUD / Global hotkeys.
  - Quyền **Automation** (AppleEvents) cho Music/Spotify/Browser.
  - Quyền **Calendar** (`EKEventStore`) cho lịch họp.
- Hỗ trợ khởi động cùng macOS bằng API chuẩn **`SMAppService.mainApp`** (từ macOS 13+).

## 3. Cấu Trúc Build SPM & Giữ Quyền Qua Các Lần Rebuild
- Quản lý project bằng **Swift Package Manager** (`Package.swift`, `swift-tools-version: 6.0`, target `.macOS(.v15)` hoặc `.macOS(.v14)`).
- Có bộ script đóng gói `.app` chuẩn trong `scripts/` (đồng bộ với các app trong `App_forMac/`):
  - `scripts/setup_signing_cert.sh`: Tạo **Self-signed Code Signing Certificate cố định** trong Keychain (`NotchIsland Dev Cert`).
  - `scripts/build_app.sh`: Build release binary (`arm64`), đóng gói `NotchIsland.app` (kèm `Info.plist`, icon, resources) và ký `codesign` bằng certificate cố định trên. Việc ký cùng 1 certificate giúp macOS Sequoia **giữ nguyên quyền Accessibility & Automation** sau mỗi lần build lại mà không bắt người dùng cấp lại từ đầu.

## 4. Kiểm Thử & Chất Lượng Code
- Mỗi thay đổi logic thuần (thuật toán Âm lịch Việt Nam, tính toán `ScreenGeometry` tai thỏ / màn hình rời, lọc thiết bị CoreAudio, debounce/state machine của Notch) phải đi kèm Unit Test trong `Tests/` và chạy pass qua `swift test`.
- Trước khi hoàn thành mỗi tính năng hoặc milestone, bắt buộc chạy `swift build` và `swift test` không có warning nghiêm trọng hay lỗi biên dịch.
