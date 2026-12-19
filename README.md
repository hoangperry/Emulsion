# Emulsion

**Phòng tối số cho phim 35 mm trên macOS.** Quét trực tiếp từ Epson GT-X900 (V700) qua USB hoặc mở một dải phim đã lưu dưới dạng TIFF. Emulsion tự căn thẳng dải phim, tách từng khung và đảo âm bản. Bạn có thể chỉnh từng ảnh rồi xuất cả loạt dưới dạng TIFF 16 bit mỗi kênh hoặc JPEG.

| Emulsion · Tự động | Emulsion · Khớp bản lab | Fujifilm Frontier SP-3000 |
| --- | --- | --- |
| ![Khung 1 sau khi đảo âm bản tự động](examples/frame-01-auto.jpg) | ![Khung 1 sau khi khớp màu theo JPEG của lab](examples/frame-01-match.jpg) | ![Bản quét Frontier của cùng khung phim](examples/frame-01-fuji.jpg) |

Hai ảnh bên trái dùng cùng một TIFF từ Epson Scan 2. Ảnh giữa dùng JPEG bên phải làm mẫu để ước lượng chiều ảnh, độ sáng và màu sắc. Kết quả cho thấy mức độ khớp với bản lab. Độ chính xác màu tuyệt đối chưa được đo bằng bảng màu chuẩn.

[Xem cả ba khung và cách đối chiếu với Frontier](examples/Frontier.adoc)

## Cài đặt

Cần **macOS 14 trở lên** và **Xcode có Swift 6** để biên dịch. Trên Mac dùng Apple Silicon, mở Terminal và chạy các lệnh sau.

```sh
git clone https://github.com/hoangperry/Emulsion.git
cd Emulsion
make arm64
open .build/arm64/Emulsion.app
```

Trên **Mac Intel**, thay hai lệnh cuối bằng `make intel` và `open .build/intel/Emulsion.app`. Dùng `make universal` để tạo một bản cho cả hai kiến trúc tại `.build/universal/Emulsion.app`. Emulsion yêu cầu chạy trực tiếp trên chip của máy và không chạy qua Rosetta. Bản Intel đã được biên dịch chéo và kiểm tra kiến trúc, chưa thử trên máy Intel thật.

**Nếu đã có TIFF**, chọn **Mở ảnh** (⌘O) và chuyển đến [Chỉnh và xuất ảnh](#chỉnh-và-xuất-ảnh). Bạn không cần kết nối máy quét hay cài SANE. Emulsion mặc định đảo âm bản với TIFF. Nếu TIFF đã là ảnh dương, tắt **Đảo âm bản**. JPEG và PNG được mở như ảnh dương đơn lẻ.

## Quét trực tiếp qua USB

Cài `scanimage` bằng Homebrew cùng kiến trúc với máy. Trên Apple Silicon, dùng Homebrew ARM trong `/opt/homebrew`.

```sh
brew install sane-backends
```

1. Đặt dải phim và kính chống vân Newton (ANR) sao cho **khe hiệu chuẩn ở đầu mặt kính vẫn trống**. Đóng Epson Scan 2. Nếu cổng USB đang bận, chọn **Thoát Epson Scanner Monitor và để tắt** khi tùy chọn này xuất hiện.
2. Mở **Quét phim**, chọn **Nhanh · 75** rồi bấm **Quét xem trước**. Dùng **Chi tiết · 150** nếu khó nhìn mép phim. Chọn một dải tự nhận hoặc kéo để vẽ lại vùng quét. Chừa phần đế phim giữa các khung để lấy mẫu màu.
3. Dùng **1.200 dpi** để xem thử cả dải. Để so chi tiết ở **2.400 hoặc 3.200 dpi**, chọn cùng một vùng nhỏ có đường nét rõ và giữ nguyên độ sáng. Bấm **Quét TIFF** và chọn tên tệp mới cho mỗi lượt. Giữ TIFF âm bản RGB 48-bit để có thể chỉnh lại màu về sau.
4. Bắt đầu với **Độ sáng TIFF** ở mức **Gốc**. Nếu kênh đỏ bão hòa, kiểm tra lại khe hiệu chuẩn rồi thử **−1**. Nếu vùng phim đậm mất chi tiết sau khi giảm độ sáng, trở về **Gốc**. Thiết lập này chỉ áp dụng khi quét TIFF.

**Khi quét lại cùng vị trí**, chọn **Nhớ vùng** ở lần đầu. Lần sau, bấm **Dùng vùng đã lưu** để bỏ qua lượt xem trước. Nếu đã di chuyển phim hoặc kính, hãy xem trước lại.

**Khi quét nhiều dải**, nút quét các dải tự nhận dùng những vùng viền xanh nét đứt và lưu mỗi dải thành một TIFF riêng. Nếu vừa kéo sửa vùng viền vàng, dùng **Quét TIFF** để quét đúng vùng đó.

## Chỉnh và xuất ảnh

1. Trong **Dải phim**, bấm để chọn khung và kéo để vẽ lại phần cắt. Dùng **Thêm** nếu thiếu khung. Khi màu nền chưa đúng, chọn **Hút nền** rồi bấm vào đế phim trống giữa hai ảnh, tránh chữ và lỗ răng.
2. Dùng **So màu** hoặc **So tông** để chọn bản thử. Nếu có JPEG từ lab của **đúng khung phim**, chọn **Công thức → Khớp bản lab cùng khung…**. Kiểm tra hai ảnh cạnh nhau trong **Bản lab** và chọn **Hoàn tác khớp màu** nếu cần.
3. Chọn **Công thức → Lưu khung và chỉnh màu…** (⌘S). Giữ JSON cạnh TIFF gốc. Để chỉnh tiếp, mở lại đúng TIFF rồi chọn **Công thức → Nạp từ JSON…**.
4. Muốn bỏ các khung có cảnh báo thiếu mép, bấm **Chỉ khung đủ** rồi chọn **Xuất ảnh → Đã chọn**. Lệnh **Cả dải** vẫn xuất mọi khung. Chọn TIFF 16-bit để chỉnh tiếp hoặc JPEG để chia sẻ.

## Hiệu năng và kiểm thử

Trên Mac dùng M4 Pro, bước căn dải, tách khung và bù sáng theo cột mất **46–47 ms** ở bản 0.2 so với **281–290 ms** ở bản 0.1. Đây là trung vị của 7 lượt sau một lượt làm nóng trên mỗi TIFF 23–24 MP. Phép đo không tính thời gian quét qua USB, đọc tệp và tạo ảnh thu nhỏ.

Chạy `make test` để kiểm thử và đo độ phủ mã. Các bài cần bản quét riêng sẽ được bỏ qua khi thiếu dữ liệu. Để kiểm tra định dạng, cài SwiftLint bằng `brew install swiftlint` rồi chạy `make lint`. Xem các lệnh trong [Makefile](Makefile).
