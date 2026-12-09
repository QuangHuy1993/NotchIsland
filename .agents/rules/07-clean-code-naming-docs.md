---
trigger: always_on
---
# Rule 07: Clean Code, Quy Chuẩn Đặt Tên File & Viết Tài Liệu (Swift / DocC)

Quy tắc bắt buộc về tổ chức mã nguồn, đặt tên file/biến/hàm và viết tài liệu cho **NotchIsland** để codebase luôn sạch, dễ bảo trì và mở rộng.

---

## 1. Quy Chuẩn Đặt Tên File & Tổ Chức Type
- **1 File = 1 Primary Type:** Tên file bắt buộc khớp chính xác với tên `struct` / `class` / `protocol` / `enum` chính bên trong (`AudioDeviceManager.swift`, `LunarCalendarEngine.swift`).
- **Tách Extension rõ ràng:** Khi một type lớn cần chia nhỏ theo nhóm chức năng, đặt tên theo mẫu `<TypeName>+<Feature>.swift` (học từ `NotchDrop`, ví dụ: `NotchViewModel+Events.swift`, `NSScreen+NotchGeometry.swift`, `Color+AlbumArt.swift`).
- **Hậu tố (Suffix) chuẩn theo vai trò:**
  - `*Manager`: Quản lý trạng thái & giao tiếp hệ thống (`NowPlayingManager`, `ThemeManager`).
  - `*Provider`: Nguồn cung cấp dữ liệu theo protocol (`SpotifyProvider`, `AppleMusicProvider`).
  - `*Controller`: Điều khiển cửa sổ AppKit (`NotchWindowController`, `MenuBarController`).
  - `*View` / `*Bar` / `*Card`: Thành phần giao diện SwiftUI (`CompactNotchView`, `AudioSwitcherBar`).
  - `*Shape`: Hình học SwiftUI (`NotchShape`).
  - `*Theme`: Gói theme (`ChristmasTheme`, `LunarNewYearTheme`).
- **Ngôn ngữ đặt tên:** Code, tên file, symbol, biến và commit message dùng **tiếng Anh chuẩn Swift API Design Guidelines** (`camelCase` cho biến/hàm, `UpperCamelCase` cho Type/Protocol). Tài liệu `README.md` và comment giải thích có thể viết tiếng Việt hoặc tiếng Anh đồng nhất.

---

## 2. Clean Code & Chia Nhỏ Module
- **SwiftUI View gọn nhẹ:** `body` của mỗi View giữ ngắn gọn (ưu tiên < 45 dòng). Nếu có nhiều khối giao diện, tách thành `private var` computed property hoặc `private struct` subview riêng.
- **Không trùng lặp logic:** Nếu 2 nơi xử lý giống nhau (ví dụ debounce, parse AppleScript, format thời gian, tạo CoreAudio property address), trích thành helper dùng chung trong `Utilities/` hoặc `private` extension.
- **Dùng Mapping / Protocol thay `if/else` dài:** Thay vì chuỗi `if/else` cho từng app nhạc hoặc từng theme, dùng Protocol (`MediaProvider`, `NotchTheme`) hoặc Dictionary mapping.
- **Sắp xếp trong file bằng `// MARK: -`:** Chia bố cục file theo thứ tự chuẩn: `// MARK: - Properties`, `// MARK: - Lifecycle`, `// MARK: - Public Methods`, `// MARK: - Private Helpers`.

---

## 3. Quy Chuẩn Viết Docs & Comments
- **DocC Comments (`///`) bắt buộc cho API nội bộ quan trọng:**
  - Mọi `protocol`, `Manager`, `Controller`, `Utility` và các hàm public/internal xử lý nghiệp vụ đều phải có `///` mô tả ngắn gọn **công dụng**, `- Parameters:` (nếu phức tạp) và `- Returns:`.
- **Comment giải thích "TẠI SAO" (Why), không giải thích "CÁI GÌ" (What):**
  - Bắt buộc ghi comment `//` giải thích lý do cho các đoạn code nhạy cảm hoặc workaround đặc thù của macOS Sequoia (ví dụ: tại sao dùng `NSAppleScript` thay `MediaRemote`, tại sao dùng `passUnretained` trong `CGEventTap`, tại sao cần `nonactivatingPanel`, hoặc lý do thuật toán Âm lịch xử lý tháng nhuận GMT+7).
  - Không để lại code comment thừa (`// old code`) hoặc `print(...)` debug trôi nổi; dùng `OSLog` (`Logger`) với subsystem `com.quanghuy.NotchIsland` và category theo module.
- **Cập nhật Tài liệu Dự án:** Sau mỗi Milestone hoàn thành hoặc khi thêm module mới, cập nhật lại `README.md` cho khớp với cấu trúc code thực tế.
