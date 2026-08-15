# Armbian Wi-Fi File Import

Tự động cấu hình Wi-Fi cho Armbian bằng file `wifi.txt` trên phân vùng
`/boot`, thẻ nhớ hoặc USB ngoài.

## Cài đặt bằng một lệnh

Chạy bằng tài khoản có quyền `sudo`:

```bash
curl -fsSL https://raw.githubusercontent.com/thuanqt/wifi_setup_armbian/main/install.sh | sudo bash
```

Nếu đang đăng nhập trực tiếp bằng `root`:

```bash
curl -fsSL https://raw.githubusercontent.com/thuanqt/wifi_setup_armbian/main/install.sh | bash
```

## Sử dụng

Tạo `wifi.txt` ở thư mục gốc của phân vùng `/boot`, thẻ nhớ hoặc USB:

```text
TEN_WIFI
MAT_KHAU_WIFI
```

Sau khi kết nối thành công, IP nội bộ được ghi vào dòng 3:

```text
TEN_WIFI
MAT_KHAU_WIFI
192.168.1.23
```

Kết quả chi tiết được ghi vào `wifi-status.txt`. Với thẻ/USB ngoài, thiết bị
được tự mount để xử lý rồi tự unmount. Hãy rút và cắm lại thẻ/USB nếu nó đã
được cắm trước khi cài đặt.

## Yêu cầu

- Armbian dùng systemd và NetworkManager.
- Card Wi-Fi được NetworkManager quản lý với tên giao diện `wlan0`.
- `wifi.txt` lưu mật khẩu dạng rõ; cần bảo quản thẻ/USB cẩn thận.

## Kiểm tra nhật ký

```bash
journalctl -u wifi-file-import.service --no-pager
journalctl -t wifi-media-import -t wifi-file-import --no-pager
```
