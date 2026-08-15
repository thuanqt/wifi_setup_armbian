#!/bin/bash
set -euo pipefail

DEVICE="${1:-}"
if [[ -z "$DEVICE" || ! -b "$DEVICE" ]]; then
  logger -t wifi-media-import "Invalid block device: $DEVICE"
  exit 1
fi

DEVICE_NAME="$(basename "$DEVICE")"
MOUNT_DIR="/run/wifi-media-import/$DEVICE_NAME"
MOUNTED_BY_US=0

cleanup() {
  if [[ "$MOUNTED_BY_US" -eq 1 ]]; then
    sync -f "$MOUNT_DIR" 2>/dev/null || true
    umount "$MOUNT_DIR" 2>/dev/null || true
  fi
  rmdir "$MOUNT_DIR" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

EXISTING_MOUNT="$(findmnt -nr -S "$DEVICE" -o TARGET 2>/dev/null | head -1 || true)"
if [[ -n "$EXISTING_MOUNT" ]]; then
  SOURCE_DIR="$EXISTING_MOUNT"
else
  mkdir -p "$MOUNT_DIR"
  mount -o rw,nosuid,nodev,noexec "$DEVICE" "$MOUNT_DIR"
  MOUNTED_BY_US=1
  SOURCE_DIR="$MOUNT_DIR"
fi

if [[ ! -f "$SOURCE_DIR/wifi.txt" ]]; then
  logger -t wifi-media-import "No wifi.txt found on $DEVICE"
  exit 0
fi

logger -t wifi-media-import "Found wifi.txt on $DEVICE"
/usr/local/sbin/wifi-file-import.sh "$SOURCE_DIR"
logger -t wifi-media-import "Finished processing wifi.txt on $DEVICE"

