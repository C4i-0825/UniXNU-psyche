#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Build Xiaomi 12X (psyche) UniXNU boot.img on a macOS or Linux host.
#
# Usage:
#   ./scripts/build-local.sh [WORKDIR]
#
# Prerequisites:
#   - macOS with Xcode (iOS 17 SDK) or Linux with UniXNU Linux toolchain
#   - git, python3 (>=3.11), dtc, mtools (mformat/mcopy), openssl
#   - ~30 GB free disk space
#   - UNIXNU_UNIQUE_CHIP_ID env var (or config/unique-chip-id.txt)
set -euo pipefail

WORK=${1:-$HOME/psyche-unixnu-build}
HERE=$(cd "$(dirname "$0")/.." && pwd)
DEVICE_NAME=psyche
DEFCONFIG=psyche_defconfig
OS_PROFILE=ipados-17.7.11-21H461
# Pinned FFT-infra/UniXNU commit qualified for SM8250 (kona) + QcomXnuUsbDebug
UNIXNU_REF=${UNIXNU_REF-476ada3f2dc7d764e57ef9bac014f14342c30360}
CHIP_ID=${UNIXNU_UNIQUE_CHIP_ID:-"0x0012C0DE00012X01"}

say() { printf '\n==> %s\n' "$*"; }
need() { command -v "$1" >/dev/null || { echo "missing required tool: $1" >&2; exit 1; }; }

need git; need python3; need dtc; need mformat; need mcopy; need openssl

mkdir -p "$WORK"
say "Workspace: $WORK"

if [ ! -d "$WORK/UniXNU/.git" ]; then
  say "Cloning FFT-infra/UniXNU (pinned $UNIXNU_REF)"
  git clone --recurse-submodules https://github.com/FFT-infra/UniXNU.git "$WORK/UniXNU"
  git -C "$WORK/UniXNU" checkout "$UNIXNU_REF"
  git -C "$WORK/UniXNU" submodule update --init --recursive
fi

if [ ! -d "$WORK/uefi/.git" ]; then
  say "Cloning FFT-infra/uefi-alioth (Mu-Silicium SM8250 base)"
  git clone --recurse-submodules https://github.com/FFT-infra/uefi-alioth.git "$WORK/uefi"
fi

say "Applying Xiaomi 12X (psyche) UEFI overlay onto $WORK/uefi"
bash "$HERE/uefi/apply.sh" "$WORK/uefi"

cd "$WORK/UniXNU"

say "Selecting defconfig: $DEFCONFIG (-D $HERE)"
./unixnu defconfig "$DEFCONFIG" -D "$HERE"
./unixnu fetch
./unixnu status --json

say "Fetching IPSW components ($OS_PROFILE)"
./unixnu ipsw info
./unixnu ipsw fetch
./unixnu tree

say "Pass 1/2: Building XNU kernel (produces reference kernel.macho for PMGR & display ABI)"
export UNIXNU_UEFI="$WORK/uefi"
export UNIXNU_DEVICE="$HERE"
export UNIXNU_DISPLAY_ABI_UNQUALIFIED=1
./unixnu build kernel

OUT="$WORK/UniXNU/out/$DEVICE_NAME/$OS_PROFILE/$DEVICE_NAME"
if [ -f "$OUT/kernel/kernel.macho" ]; then
  mkdir -p "$OUT/tree/build/xnu-prelink"
  cp -f "$OUT/kernel/kernel.macho" "$OUT/tree/build/xnu-prelink/native-owner-mobile-graphics-candidate.macho"
  [ -f "$OUT/kernel/kernel.macho.json" ] && cp -f "$OUT/kernel/kernel.macho.json" "$OUT/tree/build/xnu-prelink/native-owner-mobile-graphics-candidate.macho.json"
fi

say "Pass 2/2: Rebuilding XNU kernel with PMGR bridge & GOP display bindings"
./unixnu build kernel

say "Building Mu-Silicium UEFI firmware for psyche"
./unixnu build firmware --uefi "$WORK/uefi"

say "Assembling payload and Android boot.img"
./unixnu payload --unique-chip-id "$CHIP_ID"
./unixnu bootimg --dtb "$WORK/uefi/Resources/DTBs/psyche.dtb"

say "Done! Boot image output:"
ls -lh "$OUT"/boot*.img
