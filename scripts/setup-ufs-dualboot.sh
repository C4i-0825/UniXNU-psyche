#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Xiaomi 12X (psyche) Slot A/B + UFS Dual-Boot Helper
#
# Inspired by thyids/hakios-xiaomi-munch (v1.0-k40s-ufs):
#   - Slot A (boot_a + Android userdata): untouched stock/custom Android
#   - Slot B (boot_b): UniXNU boot.img (~176 MiB payload, fits 192 MiB boot_b)
#   - UFS LUN 0: read actual userdata GPT LBAs for board.toml [userdata]
#
# Usage:
#   ./scripts/setup-ufs-dualboot.sh inspect          # Read GPT userdata LBAs via adb (root/recovery)
#   ./scripts/setup-ufs-dualboot.sh test <boot.img>  # Safe RAM-only test via `fastboot boot` (nothing flashed)
#   ./scripts/setup-ufs-dualboot.sh flash-slot-b <boot.img>  # Flash UniXNU to boot_b and switch to Slot B
#   ./scripts/setup-ufs-dualboot.sh back-to-android  # Switch active slot back to Slot A
set -euo pipefail

cmd=${1:-help}
img=${2:-}

case "$cmd" in
  inspect)
    echo "=== Reading Xiaomi 12X (psyche) UFS LUN 0 GPT (requires adb root or TWRP/OrangeFox) ==="
    adb shell "sgdisk --print /dev/block/sda | grep -i userdata || parted /dev/block/sda unit s print | grep -i userdata"
    echo ""
    echo "Copy the Start LBA and End LBA (in 4096-byte sectors, hex) into board.toml [userdata]:"
    echo "  first_lba = 0x..."
    echo "  last_lba  = 0x..."
    echo "  lba_bytes = 4096"
    ;;
  test)
    [ -f "$img" ] || { echo "Usage: $0 test <path/to/boot.img>" >&2; exit 1; }
    echo "=== Verifying device in fastboot ==="
    fastboot getvar product
    echo "=== Booting $img temporarily from RAM (no partition modified) ==="
    fastboot boot "$img"
    ;;
  flash-slot-b)
    [ -f "$img" ] || { echo "Usage: $0 flash-slot-b <path/to/boot.img>" >&2; exit 1; }
    echo "=== Checking current slot (Slot A will be kept for Android) ==="
    fastboot getvar current-slot
    fastboot getvar product
    echo "=== Flashing $img to boot_b (Slot B) ==="
    fastboot flash boot_b "$img"
    echo "=== Switching active slot to b (run '$0 back-to-android' in fastboot to return to Android) ==="
    fastboot set_active b
    fastboot reboot
    ;;
  back-to-android)
    echo "=== Switching active slot back to a (Android) ==="
    fastboot set_active a
    fastboot reboot
    ;;
  *)
    cat <<'EOF'
Xiaomi 12X (psyche) UniXNU Slot-B UFS Dual-Boot Helper

Commands:
  inspect                  Read UFS LUN 0 userdata GPT LBA range via adb (TWRP/root)
  test <boot.img>          Safe temporary boot via `fastboot boot` (nothing written)
  flash-slot-b <boot.img>  Flash UniXNU boot.img to boot_b & switch active slot to B
  back-to-android          Switch active slot back to A (Android)
EOF
    ;;
esac
