#!/bin/bash
set -euo pipefail

BOOT_DIR="${1:-/boot}"
if [[ ! -d "$BOOT_DIR" ]]; then
  logger -t wifi-file-import "Source directory does not exist: $BOOT_DIR"
  exit 1
fi
BOOT_DIR="$(readlink -f "$BOOT_DIR")"
WIFI_FILE="$BOOT_DIR/wifi.txt"
STATUS_FILE="$BOOT_DIR/wifi-status.txt"
LOCK_FILE="/run/wifi-file-import.lock"

exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

write_status() {
  local state="$1"
  local message="$2"
  local tmp_file="${STATUS_FILE}.tmp"

  {
    printf '%s\n' "$state"
    printf 'time=%s\n' "$(date -Ins)"
    printf 'ssid=%s\n' "$SSID"
    printf 'message=%s\n' "$message"
  } >"$tmp_file"
  mv -f "$tmp_file" "$STATUS_FILE"
  sync -f "$BOOT_DIR" 2>/dev/null || true
}

write_wifi_file() {
  local local_ip="$1"
  local tmp_file="${WIFI_FILE}.tmp"

  {
    printf '%s\n' "$SSID"
    printf '%s\n' "$PASSWORD"
    printf '%s\n' "$local_ip"
  } >"$tmp_file"
  mv -f "$tmp_file" "$WIFI_FILE"
  sync -f "$BOOT_DIR" 2>/dev/null || true
}

get_local_ip() {
  ip -4 -o addr show dev wlan0 scope global 2>/dev/null |
    awk 'NR == 1 { split($4, parts, "/"); print parts[1] }'
}

if [[ ! -f "$WIFI_FILE" ]]; then
  exit 0
fi

# Allow a file copied while the machine is running to finish writing.
sleep 2
[[ -f "$WIFI_FILE" ]] || exit 0

SSID="$(sed -n '1p' "$WIFI_FILE")"
PASSWORD="$(sed -n '2p' "$WIFI_FILE")"
RECORDED_IP="$(sed -n '3p' "$WIFI_FILE")"
SSID="${SSID%$'\r'}"
PASSWORD="${PASSWORD%$'\r'}"
RECORDED_IP="${RECORDED_IP%$'\r'}"
SSID="${SSID#$'\xEF\xBB\xBF'}"

if [[ -z "$SSID" ]]; then
  write_status "ERROR" "Dong 1 (ten Wi-Fi) dang trong"
  logger -t wifi-file-import "wifi.txt rejected: empty SSID"
  exit 1
fi

if [[ -n "$PASSWORD" && ( "${#PASSWORD}" -lt 8 || "${#PASSWORD}" -gt 64 ) ]]; then
  write_status "ERROR" "Mat khau WPA phai dai tu 8 den 64 ky tu"
  logger -t wifi-file-import "wifi.txt rejected for SSID '$SSID': invalid password length"
  exit 1
fi

logger -t wifi-file-import "Applying Wi-Fi configuration for SSID: $SSID"

nmcli radio wifi on || true
nmcli device set wlan0 managed yes || true
ip link set wlan0 up || true

for _ in $(seq 1 20); do
  if nmcli -t -f GENERAL.STATE device show wlan0 2>/dev/null | grep -Eq '^GENERAL.STATE:(30|100) '; then
    break
  fi
  sleep 1
done

CURRENT_UUID="$(nmcli -g GENERAL.CON-UUID device show wlan0 2>/dev/null || true)"
CURRENT_SSID=""
CURRENT_PSK=""
CURRENT_IP="$(get_local_ip)"

if [[ -n "$CURRENT_UUID" ]]; then
  CURRENT_SSID="$(nmcli -g 802-11-wireless.ssid connection show uuid "$CURRENT_UUID" 2>/dev/null || true)"
  CURRENT_PSK="$(nmcli -s -g 802-11-wireless-security.psk connection show uuid "$CURRENT_UUID" 2>/dev/null || true)"
fi

if [[ "$CURRENT_SSID" = "$SSID" && "$CURRENT_PSK" = "$PASSWORD" && -n "$CURRENT_IP" ]]; then
  if [[ "$RECORDED_IP" != "$CURRENT_IP" ]]; then
    write_wifi_file "$CURRENT_IP"
  fi
  write_status "SUCCESS" "Wi-Fi da ket noi; IP noi bo: $CURRENT_IP"
  logger -t wifi-file-import "Wi-Fi already connected for SSID '$SSID'; local IP: $CURRENT_IP"
  unset PASSWORD CURRENT_PSK
  exit 0
fi

network_visible() {
  nmcli -t --escape no -f SSID device wifi list ifname wlan0 2>/dev/null |
    grep -Fxq -- "$SSID"
}

NETWORK_FOUND=0
for attempt in $(seq 1 6); do
  logger -t wifi-file-import "Scanning for SSID '$SSID' (attempt $attempt/6)"
  nmcli device wifi rescan ifname wlan0 >/dev/null 2>&1 || true
  sleep 3
  if network_visible; then
    NETWORK_FOUND=1
    break
  fi
done

if [[ "$NETWORK_FOUND" -ne 1 ]]; then
  write_status "ERROR" "Khong tim thay Wi-Fi sau 6 lan quet; wifi.txt duoc giu de thu lai"
  logger -t wifi-file-import "SSID not found after repeated scans: $SSID"
  exit 1
fi

OLD_WIFI_UUID="$(nmcli -g GENERAL.CON-UUID device show wlan0 2>/dev/null || true)"
CON_NAME="wifi-file-$SSID"
nmcli connection delete id "$CON_NAME" >/dev/null 2>&1 || true

CONNECT_OK=0
if [[ -n "$PASSWORD" ]]; then
  if timeout 75 nmcli device wifi connect "$SSID" password "$PASSWORD" ifname wlan0 name "$CON_NAME"; then
    CONNECT_OK=1
  fi
else
  if timeout 75 nmcli device wifi connect "$SSID" ifname wlan0 name "$CON_NAME"; then
    CONNECT_OK=1
  fi
fi

if [[ "$CONNECT_OK" -ne 1 ]]; then
  nmcli connection delete id "$CON_NAME" >/dev/null 2>&1 || true
  if [[ -n "$OLD_WIFI_UUID" ]]; then
    nmcli connection up uuid "$OLD_WIFI_UUID" ifname wlan0 >/dev/null 2>&1 || true
  fi
  write_status "ERROR" "Ket noi that bai; kiem tra mat khau. wifi.txt duoc giu de thu lai"
  logger -t wifi-file-import "Connection failed for SSID: $SSID"
  exit 1
fi

LOCAL_IP=""
for _ in $(seq 1 20); do
  LOCAL_IP="$(get_local_ip)"
  [[ -n "$LOCAL_IP" ]] && break
  sleep 1
done

if [[ -z "$LOCAL_IP" ]]; then
  nmcli connection delete id "$CON_NAME" >/dev/null 2>&1 || true
  if [[ -n "$OLD_WIFI_UUID" ]]; then
    nmcli connection up uuid "$OLD_WIFI_UUID" ifname wlan0 >/dev/null 2>&1 || true
  fi
  write_status "ERROR" "Da ket noi nhung khong nhan duoc IPv4; wifi.txt duoc giu de thu lai"
  logger -t wifi-file-import "Connection for SSID '$SSID' did not receive an IPv4 address"
  unset PASSWORD
  exit 1
fi

ACTIVE_UUID="$(nmcli -g GENERAL.CON-UUID device show wlan0)"
nmcli connection modify uuid "$ACTIVE_UUID" connection.autoconnect yes connection.autoconnect-priority 100

while IFS=: read -r uuid type; do
  [[ "$type" = "802-11-wireless" ]] || continue
  [[ "$uuid" = "$ACTIVE_UUID" ]] && continue
  nmcli connection delete uuid "$uuid" >/dev/null 2>&1 || true
done < <(nmcli -t -f UUID,TYPE connection show)

nmcli connection modify uuid "$ACTIVE_UUID" connection.id "$SSID"

write_wifi_file "$LOCAL_IP"
write_status "SUCCESS" "Da ket noi va luu cau hinh Wi-Fi; IP noi bo: $LOCAL_IP"
logger -t wifi-file-import "Wi-Fi configuration applied successfully for SSID '$SSID'; local IP: $LOCAL_IP"
unset PASSWORD
