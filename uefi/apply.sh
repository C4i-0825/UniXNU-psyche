#!/usr/bin/env bash
# Apply the Redmi K40S (psyche) platform onto a Mu-Silicium checkout.
#
#   uefi/apply.sh /path/to/uefi-alioth
#
# The base checkout is https://github.com/FFT-infra/uefi-alioth, the Mu-Silicium
# fork that already carries the UniXNU boot manager, the RamDisk block driver,
# DarwinBoot and the SM8250 (kona) platform includes. This overlay adds the
# psyche platform and its build-time inputs:
#
#   Platforms/Xiaomi/psychePkg/       DSC, FDF, memory map, configuration map
#   Resources/Configs/psyche.toml    UEFI FD base/size and Android boot image layout
#   Resources/DTBs/psyche.dts/.dtb   firmware device tree appended to the boot image
#   Silicium-ACPI/.../psyche/        DSDT package the DSC names (currently alioth's)
#   Binaries/psyche/                 vendor DXE inputs
#
# The vendor DXE set is the SM8250 reference set shipped in Binaries/alioth.
# Until a psyche dump is extracted from the retail UEFI partition, the build uses
# that copy; see docs/03-real-device-test.md, step D2, for the extraction.
set -euo pipefail

uefi=${1:?usage: uefi/apply.sh /path/to/uefi-alioth}
overlay=$(cd "$(dirname "$0")" && pwd)
[ -f "$uefi/Platforms/Xiaomi/aliothPkg/alioth.dsc" ] || {
  echo "apply.sh: $uefi is not a uefi-alioth checkout" >&2
  exit 1
}

install -d "$uefi/Platforms/Xiaomi" "$uefi/Resources/Configs" "$uefi/Resources/DTBs" \
  "$uefi/Silicium-ACPI/Platforms/Xiaomi"
rm -rf "$uefi/Platforms/Xiaomi/psychePkg"
cp -a "$overlay/psychePkg" "$uefi/Platforms/Xiaomi/psychePkg"
cp -a "$overlay/Resources/Configs/psyche.toml" "$uefi/Resources/Configs/psyche.toml"
cp -a "$overlay/Resources/DTBs/psyche.dts" "$uefi/Resources/DTBs/psyche.dts"
cp -a "$overlay/Silicium-ACPI/Platforms/Xiaomi/psyche" "$uefi/Silicium-ACPI/Platforms/Xiaomi/psyche"

# The preflight check (scripts/check-psyche.py) requires every Binaries/psyche
# input named by the DSC/FDF includes. The SM8250 reference set is the starting
# point; any file dropped under uefi/Binaries/psyche/ overrides the same path,
# which is how a driver extracted from the K40S's own XBL replaces the reference.
if [ ! -d "$uefi/Binaries/psyche" ]; then
  cp -a "$uefi/Binaries/alioth" "$uefi/Binaries/psyche"
fi
if [ -d "$overlay/Binaries/psyche" ]; then
  cp -a "$overlay/Binaries/psyche/." "$uefi/Binaries/psyche/"
  echo "apply.sh: applied board binary overrides from uefi/Binaries/psyche"
fi

dtc -I dts -O dtb -o "$uefi/Resources/DTBs/psyche.dtb" "$uefi/Resources/DTBs/psyche.dts"
echo "apply.sh: psyche platform installed in $uefi"
