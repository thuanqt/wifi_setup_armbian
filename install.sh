#!/bin/bash
set -euo pipefail

REPO="${WIFI_IMPORT_REPO:-thuanqt/wifi_setup_armbian}"
REF="${WIFI_IMPORT_REF:-main}"
BASE_URL="https://raw.githubusercontent.com/${REPO}/${REF}"
TMP_DIR="$(mktemp -d /tmp/armbian-wifi-file-import.XXXXXX)"

cleanup() {
  rm -rf -- "$TMP_DIR"
}
trap cleanup EXIT INT TERM

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  printf 'Loi: hay chay lenh cai dat bang quyen root.\n' >&2
  printf 'Vi du: curl -fsSL %s/install.sh | sudo bash\n' "$BASE_URL" >&2
  exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
  printf 'Loi: can co curl de tai bo cai dat.\n' >&2
  exit 1
fi

if ! command -v systemctl >/dev/null 2>&1; then
  printf 'Loi: he thong khong su dung systemd.\n' >&2
  exit 1
fi

if ! command -v nmcli >/dev/null 2>&1; then
  if command -v apt-get >/dev/null 2>&1; then
    printf 'Dang cai NetworkManager...\n'
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y network-manager
  else
    printf 'Loi: khong tim thay nmcli/NetworkManager.\n' >&2
    exit 1
  fi
fi

FILES=(
  wifi-file-import.sh
  wifi-media-import.sh
  wifi-file-import.service
  wifi-file-import.path
  wifi-media-import@.service
  90-wifi-media-import.rules
  WIFI-HUONG-DAN.txt
)

printf 'Dang tai bo cai tu GitHub %s (%s)...\n' "$REPO" "$REF"
for file in "${FILES[@]}"; do
  curl --proto '=https' --tlsv1.2 -fsSL \
    "$BASE_URL/$file" -o "$TMP_DIR/$file"
done

bash -n "$TMP_DIR/wifi-file-import.sh" "$TMP_DIR/wifi-media-import.sh"

BACKUP_DIR="/root/wifi-file-import-backups/install-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP_DIR"
for target in \
  /usr/local/sbin/wifi-file-import.sh \
  /usr/local/sbin/wifi-media-import.sh \
  /etc/systemd/system/wifi-file-import.service \
  /etc/systemd/system/wifi-file-import.path \
  /etc/systemd/system/wifi-media-import@.service \
  /etc/udev/rules.d/90-wifi-media-import.rules \
  /boot/WIFI-HUONG-DAN.txt; do
  if [[ -e "$target" ]]; then
    cp -a -- "$target" "$BACKUP_DIR/"
  fi
done

install -m 0755 "$TMP_DIR/wifi-file-import.sh" /usr/local/sbin/wifi-file-import.sh
install -m 0755 "$TMP_DIR/wifi-media-import.sh" /usr/local/sbin/wifi-media-import.sh
install -m 0644 "$TMP_DIR/wifi-file-import.service" /etc/systemd/system/wifi-file-import.service
install -m 0644 "$TMP_DIR/wifi-file-import.path" /etc/systemd/system/wifi-file-import.path
install -m 0644 "$TMP_DIR/wifi-media-import@.service" /etc/systemd/system/wifi-media-import@.service
install -m 0644 "$TMP_DIR/90-wifi-media-import.rules" /etc/udev/rules.d/90-wifi-media-import.rules
install -m 0644 "$TMP_DIR/WIFI-HUONG-DAN.txt" /boot/WIFI-HUONG-DAN.txt

systemctl daemon-reload
udevadm control --reload-rules
systemctl enable --now wifi-file-import.path
systemctl enable wifi-file-import.service

if [[ -f /boot/wifi.txt ]]; then
  printf 'Da tim thay /boot/wifi.txt, dang xu ly...\n'
  if ! systemctl start wifi-file-import.service; then
    printf 'Canh bao: chua ket noi duoc Wi-Fi. Xem /boot/wifi-status.txt hoac journalctl -u wifi-file-import.service.\n' >&2
  fi
fi

printf '\nCai dat thanh cong.\n'
printf -- '- File huong dan: /boot/WIFI-HUONG-DAN.txt\n'
printf -- '- The/USB ngoai: rut ra va cam lai sau khi cai dat.\n'
printf -- '- Thu muc sao luu: %s\n' "$BACKUP_DIR"
