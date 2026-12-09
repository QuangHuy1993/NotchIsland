---
trigger: always_on
---
# Rule 04: Lịch Âm Việt Nam, EventKit & Các Tiện Ích Mở Rộng

Quy tắc thiết kế cho hệ thống Lịch Âm, Lịch Họp, Khay File Tạm, Custom HUD và các module tiện ích bổ trợ trên **NotchIsland**.

## 1. Ngày Giờ & Lịch Âm Việt Nam (`CalendarManager`)
- **Độ chính xác Âm lịch Việt Nam (GMT+7):**
  - Âm lịch Việt Nam tính theo múi giờ **UTC+7 (`Asia/Ho_Chi_Minh`)**, có thể lệch 1 ngày vào các tháng giáp ranh/năm nhuận so với lịch Trung Quốc (UTC+8) nếu dùng `Calendar(identifier: .chinese)` mặc định không cấu hình cẩn thận.
  - Bắt buộc cài đặt **thuật toán tính Âm lịch Việt Nam (chuẩn Hồ Ngọc Đức)** hoặc đối chiếu chéo `Calendar(identifier: .chinese)` + `TimeZone(identifier: "Asia/Ho_Chi_Minh")` bằng bộ Unit Test gồm các mốc Rằm, Mùng 1, Tết Nguyên Đán và tháng Nhuận.
  - Hiển thị thông minh: ở trạng thái thu gọn có thể hiện gọn ngày Dương + Âm (ví dụ `09/12 · 01/11 ÂL`); khi mở rộng hiện đầy đủ Can Chi (năm/tháng/ngày), ngày Rằm/Mùng 1 nổi bật tinh tế.
- **Tích hợp `EventKit` (`EKEventStore`):**
  - Xin quyền truy cập lịch chuẩn macOS 14+/15+ (`requestFullAccessToEvents`).
  - Chỉ truy vấn sự kiện trong khung thời gian ngắn (hôm nay và 24 giờ tới), tự làm mới khi nhận thông báo `NSNotification.Name.EKEventStoreChanged` — không polling định kỳ.

## 2. Khay Chứa File Tạm & AirDrop (Chắt lọc từ `NotchDrop`)
- Cho phép kéo-thả file/ảnh vào vùng Notch (`NSDraggingDestination` / `.onDrop`) để giữ tạm khi di chuyển giữa các Desktop Spaces hoặc app.
- Khi người dùng bắt đầu kéo file di chuyển gần cạnh trên màn hình, tự động mở vùng Drop Zone trên Notch để đón file.
- **Lưu trữ an toàn:** Copy hoặc tạo security bookmark lưu vào `~/Library/Application Support/NotchIsland/Shelf/` kèm metadata ngày thêm; hỗ trợ xóa tự động các file tạm quá hạn (mặc định 24h) để không phình ổ đĩa.
- Hỗ trợ kéo file từ Notch thả ngược vào Slack/Discord/Finder và nút chia sẻ nhanh qua **`NSSharingService(named: .sendViaAirDrop)`**.

## 3. Custom HUD Thay Thế OSD Mặc Định (Chắt lọc từ `boring.notch` & `CGEventTap`)
- Bắt phím đa phương tiện (Volume Up/Down/Mute, Display Brightness, Keyboard Backlight) qua `CGEventTapCreate` (`.cghidEventTap`, `.headInsertEventTap`) để chặn HUD xám mặc định (`OSDUIHelper`) và vẽ thanh progress bar mảnh ngay dưới Notch.
- **An toàn bộ nhớ & tương thích:**
  - Trong callback C của `CGEventTap`, bắt buộc quản lý `Unmanaged<CGEvent>` chuẩn xác (`passUnretained` khi trả về hoặc đọc dữ liệu), tuyệt đối không để rò rỉ bộ nhớ (memory leak) qua thời gian dài sử dụng.
  - Kiểm tra quyền Accessibility (`AXIsProcessTrusted()`) trước khi khởi tạo tap; nếu chưa có quyền thì tắt tính năng Custom HUD một cách êm ái và hiện nút xin quyền trong Settings.
  - Cung cấp toggle tắt riêng **Brightness HUD interception** trong Settings để tránh xung đột với app điều khiển màn hình ngoài (như *BetterDisplay* / *MonitorControl*).

## 4. Các Module Phụ Trợ (Bật/Tắt Độc Lập & Tải Lười)
- **Pin & Thiết bị Bluetooth:** Chỉ cập nhật khi có sự kiện kết nối/ngắt Bluetooth hoặc chu kỳ thưa (30–60 giây) để tránh hao pin.
- **System Monitor tối giản (CPU / RAM / Nhiệt độ / Network Up-Down):** Chỉ chạy vòng lặp đọc chỉ số (`host_statistics` / `sysctl`) khi module này đang được bật hiển thị trên Notch hoặc khi người dùng đang mở tab Monitor.
- **Pomodoro / Timer nhanh:** Tính thời gian còn lại dựa trên mốc `targetEndDate: Date` thay vì trừ biến đếm mỗi giây, đảm bảo chính xác tuyệt đối kể cả khi MacBook Sleep/Wake.
