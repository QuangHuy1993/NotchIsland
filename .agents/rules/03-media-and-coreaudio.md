---
trigger: always_on
---
# Rule 03: Tích Hợp Nhạc Trên Sequoia 15.4+ & CoreAudio Output Switcher

Quy tắc bắt buộc cho 2 module cốt lõi: **Now Playing (Xem & điều khiển bài hát)** và **Quick Audio Output Switcher (Chuyển nhanh thiết bị âm thanh)**.

## 1. Kiến trúc Hybrid Now Playing (Ưu tiên YouTube & YouTube Music trên Sequoia 15.4+)
- **Cảnh báo nền tảng (Chắt lọc từ `boring.notch` & `mediaremote-adapter`):**
  - Từ **macOS Sequoia 15.4+**, Apple đã khóa quyền truy cập `MediaRemote.framework` (`MRMediaRemoteGetNowPlayingInfo`) đối với các app bên thứ ba không có private entitlement.
  - **Cấm** thiết kế app phụ thuộc duy nhất vào `MediaRemote`.
- **Kiến trúc `MediaProvider` đa tầng (Tối ưu cho YouTube & YouTube Music):**
  1. **Tầng Ưu Tiên 1 — `BrowserMediaProvider` (YouTube & YouTube Music trên Chrome / Arc / Safari / Brave / Edge / PWA):**
     - Chỉ query các trình duyệt đang thực sự chạy (`NSWorkspace.shared.runningApplications`), **tuyệt đối không** tự khởi chạy trình duyệt khi chưa mở.
     - Lọc các tab có URL chứa `music.youtube.com` hoặc `youtube.com/watch` (ưu tiên tab YouTube Music hoặc tab đang active/phát âm thanh).
     - **2 chế độ đọc & điều khiển thông minh:**
       - *Chế độ Đầy đủ (nếu bật "Allow JavaScript from Apple Events"):* Đọc trực tiếp `navigator.mediaSession.metadata` (`title`, `artist`, `album`, `artwork`), trạng thái `<video>.paused`, `currentTime`, `duration` và điều khiển Play/Pause/Next/Prev chuẩn xác từng bài.
       - *Chế độ Nhẹ Fallback (không cần bật cờ Developer):* Đọc `title` + `URL` tab qua `NSAppleScript` chuẩn (tách tên bài/kênh, suy ra thumbnail `i.ytimg.com/vi/<videoID>/hqdefault.jpg` cho YouTube) và điều khiển Play/Pause/Next/Prev bằng giả lập Media Key (`NX_KEYTYPE_PLAY`, `NX_KEYTYPE_NEXT`, `NX_KEYTYPE_PREVIOUS`).
  2. **Tầng Ưu Tiên 2 — YouTube Music Desktop App (nếu có dùng app ngoài như `th-ch/youtube-music`):**
     - Hỗ trợ kết nối local API / WebSocket (nếu bật) để lấy trạng thái realtime mà không cần AppleScript.
  3. **Tầng Phụ (Optional) — Apple Music & Spotify:**
     - Hỗ trợ qua `NSDistributedNotificationCenter` (`com.apple.Music.playerInfo`, `com.spotify.client.PlaybackStateChanged`) + `NSAppleScript` làm nguồn dự phòng khi thỉnh thoảng mở, không polling nếu app không chạy.
- **Smart Polling & Cache Ảnh Bìa (Giữ CPU ~0%):**
  - Trình duyệt không bắn notification hệ thống khi đổi video, nên áp dụng **Smart Polling**: chỉ check tab nhẹ mỗi 2–3 giây khi rảnh; khi đang phát chỉ tự tăng `elapsedTime` nội bộ và đồng bộ lại với trình duyệt mỗi 4–5 giây (hoặc ngay khi bấm nút điều khiển).
  - **Cache Artwork:** Tải và cache ảnh bìa (`i.ytimg.com` / `lh3.googleusercontent.com`) theo `videoID` hoặc `title + artist` (giữ tối đa ~15–20 ảnh gần nhất trong `NSCache`), tuyệt đối không fetch lại URL ảnh mỗi tick.

## 2. Chuyển Đổi Đầu Ra Âm Thanh Nhanh (`AudioDeviceManager` via CoreAudio)
- **Giao tiếp trực tiếp CoreAudio HAL** (hoặc thông qua Swift wrapper `SimplyCoreAudio`), không dùng AppleScript giả lập click UI Control Center.
- **Lọc đúng thiết bị đầu ra:**
  - Duyệt `kAudioHardwarePropertyDevices` trên `kAudioObjectSystemObject`.
  - Chỉ giữ thiết bị có stream output (`kAudioDevicePropertyStreamConfiguration` với scope `kAudioObjectPropertyScopeOutput` trả về `size > 0` và có ít nhất 1 channel).
  - Bỏ qua các thiết bị ảo không mong muốn nếu người dùng ẩn trong Settings (cho phép pin/ẩn thiết bị).
- **Định danh bền vững bằng `UID`:**
  - `AudioDeviceID` có thể thay đổi mỗi lần cắm rút thiết bị hoặc `coreaudiod` khởi động lại. Luôn lấy và lưu cấu hình/thứ tự ưu tiên theo `kAudioDevicePropertyDeviceUID` (CFString).
- **Chuyển đổi đồng bộ cả Output & System Alert:**
  - Khi user chọn thiết bị mới, ghi đồng thời cả:
    1. `kAudioHardwarePropertyDefaultOutputDevice` (âm thanh chính: nhạc, video, game)
    2. `kAudioHardwarePropertyDefaultSystemOutputDevice` (âm báo hệ thống)
- **Realtime Listener & UX:**
  - Đăng ký `AudioObjectAddPropertyListenerBlock` cho `kAudioHardwarePropertyDevices` và `kAudioHardwarePropertyDefaultOutputDevice` để UI tự động hiện/ẩn AirPods hoặc loa ngoài ngay khi kết nối Bluetooth/cắm jack.
  - UX nhanh tại Notch:
    - Hàng icon thiết bị (MacBook Speakers / AirPods / Headphone / External Display) bấm **1 lần** để chuyển ngay.
    - Hỗ trợ cử chỉ **`Option + Scroll`** trên vùng Notch để lướt chuyển nhanh thiết bị đầu ra hoặc chỉnh volume tức thì (có tùy chọn bật/tắt).
