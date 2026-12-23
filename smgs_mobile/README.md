# SMGS · Ứng dụng khách tham quan

Ứng dụng Flutter này dành cho **Visitor (Khách tham quan)**. Ba vai trò còn lại của hệ thống — Admin, Museum Staff và System Staff — sử dụng cổng React + Vite tại `../smgs_web`.

Ứng dụng đã có các luồng gọi backend cho đăng nhập và dữ liệu nghiệp vụ. Khách dùng tài khoản được tạo trên backend; không coi các tài khoản/dữ liệu mô phỏng trong tài liệu cũ là tài khoản production.

## Chạy trên web khi chưa có simulator

```powershell
cd D:\SEP409\FrontEnd\smgs_mobile
flutter pub get
flutter run -d chrome
```

Kiểm tra bằng `flutter analyze` và `flutter test test/main_flows_test.dart`.

## Định vị tự động khi mở app

App tự xin quyền vị trí ở lần mở đầu tiên và theo dõi trong lúc đang sử dụng, xuyên suốt các tab/màn hình. Chấp nhận quyền **Chỉ khi dùng ứng dụng** là đủ. Khi ra nền app tạm dừng; quay về app tự kiểm tra quyền/GPS và tiếp tục. Không tự mở lại hộp thoại quyền sau khi khách từ chối; thẻ vị trí trên Trang chủ dẫn tới Cài đặt để cấp lại. Đây không phải dịch vụ theo dõi nền với quyền **Luôn cho phép**.

Android yêu cầu cập nhật GPS mỗi 3 giây khi app đang mở. Trang chủ hiển thị bảo tàng ở gần khi khoảng cách cộng sai số nằm trong 150 m. Để báo **Đã đến khu vực … (GPS)**, app cần ít nhất hai mẫu cách nhau từ 5 giây, mỗi mẫu có sai số tối đa 25 m và khoảng cách cộng sai số trong 60 m tính từ tọa độ bảo tàng. Nếu vùng sai số còn chạm phạm vi 150 m của bảo tàng khác, app chờ thêm dữ liệu. Thời gian thực tế phụ thuộc tín hiệu GPS và thời điểm tải được tọa độ bảo tàng. Khách quét QR tại cổng/phòng khi cần xác định phòng hoặc tầng.

Kiểm thử: `flutter test test/automatic_location_test.dart test/museum_presence_test.dart`. Kiểm tra thực địa trên điện thoại thật để đánh giá sai số tại từng bảo tàng; test mô phỏng không chứng minh độ chính xác GPS trong nhà.

## Build APK trên GitHub Actions (main)

Mở **Actions → Android APK → Run workflow → main**. APK cũng tự build khi code mobile hoặc workflow được push lên main. Sau khi job thành công, tải **Artifacts → smgs-android-apk-<run number>**, giải nén rồi cài file `.apk`. Artifact có thêm SHA-256 và được giữ 14 ngày.

APK và bản Flutter release mặc định gọi trực tiếp `https://smgs-15-207-192-10.sslip.io` tại Mumbai. App tự thêm `/api`. Khi chạy workflow, input `api_base_url` được ưu tiên trước biến `MOBILE_API_BASE_URL` của repository và URL mặc định. Khi build thủ công, dùng `--dart-define=API_BASE_URL=...` để đổi máy chủ. Thiết bị đã cài APK cũ cần cập nhật bản mới.

TTS/Vision là dịch vụ riêng: cấu hình input `tts_base_url`/`vision_base_url` hoặc variable `MOBILE_TTS_BASE_URL`/`MOBILE_VISION_BASE_URL` khi đã deploy chúng. Nếu bỏ trống, app giữ default hiện có; APK build thành công không chứng minh các dịch vụ AI đang hoạt động. Hai đường dẫn `/ai-tts/health` và `/ai-vision/health` trên domain web hiện trả 404 tại lần kiểm tra này. Không đưa service key bí mật vào URL/defines của APK.

SDK: Flutter **3.47.4**, Java **17**. Workflow chạy test rồi `flutter build apk --release` và upload APK universal để cài demo. Gradle hiện ký release bằng debug signing; đây không phải bản ký phát hành Play Store. Các runner có thể dùng debug key khác nhau giữa các lần build, nên Android có thể yêu cầu gỡ bản demo cũ trước khi cài bản mới nếu chữ ký không khớp. Dữ liệu local của app có thể mất khi gỡ.

Workflow source: `.github/workflows/android-apk.yml`. URL được truyền qua file JSON, không được thực thi như shell command. Không phát hành APK từ pull request.
