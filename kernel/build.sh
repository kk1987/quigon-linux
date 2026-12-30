#!/bin/bash
# Configure and build the quigon kernel natively on arm64. Run fetch.sh and patch.sh first.
#   build.sh [N]     release number: LOCALVERSION=-quigon-kkN (default 1)
#   S=linux-7.4 O=build-7.4 build.sh 2     another tree and output directory (default linux-next, build)
# Output: $W/$O (Image, mt8189-quigon-kk.dtb), $W/$O-modroot (stripped modules), $W/$O.log
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); W=${W:-$HOME/code/quigon-kernel}; n=${1:-1}
src=$W/${S:-linux-next} out=$W/${O:-build} X=$W/permux/kernel/config
mkdir -p "$out" "$W/empty-initramfs"
"$W/quigon-port/scripts/mainline-config.sh" "$src" "$out" "$W/empty-initramfs"
"$src/scripts/config" --file "$out/.config" --set-str INITRAMFS_SOURCE "" --set-str LOCALVERSION "-quigon-kk$n" \
  -e RD_ZSTD -e RD_GZIP -e EXT4_FS -e BTRFS_FS -e BTRFS_FS_POSIX_ACL -m VFAT_FS -m FUSE_FS -m OVERLAY_FS \
  -e USB_STORAGE -e USB_UAS -e BLK_DEV_SD -e USB_HID -e HID_GENERIC -e HID_MULTITOUCH -e USB_XHCI_MTK -e USB_ONBOARD_DEV \
  -m LEDS_CROS_EC -e CROS_KBD_LED_BACKLIGHT -e I2C_HID_OF -e MMC_MTK -e SCSI_UFSHCD -e SCSI_UFSHCD_PLATFORM -e SCSI_UFS_MEDIATEK
grep -vE 'RUST|ANDROID_BINDER|APPARMOR|^CONFIG_LSM=|^CONFIG_(BLK_DEV_DM|DM_CRYPT)=' "$X/debian.config" "$X/permux.config" -h > "$out/extra.config"
cat "$here/quigon.config" >> "$out/extra.config"
"$src/scripts/kconfig/merge_config.sh" -m -O "$out" "$out/.config" "$out/extra.config" > /dev/null
M=(make -C "$src" -s ARCH=arm64 O="$out" KCFLAGS=-mtune=cortex-a76.cortex-a55)
"${M[@]}" olddefconfig
echo "options that did not stick:"
grep -E '^CONFIG_' "$out/extra.config" | while IFS= read -r l; do grep -qxF "$l" "$out/.config" || echo "  $l"; done
[[ -n ${CONFIG_ONLY:-} ]] && exit 0
cp "$here"/dts/*.dts "$src/arch/arm64/boot/dts/mediatek/"
"${M[@]}" -j"${JOBS:-$(nproc)}" Image modules mediatek/mt8189-quigon-kk.dtb > "$out.log" 2>&1 ||
  { echo "BUILD FAILED"; grep -nE 'error:|Error |undefined' "$out.log" | head -30; exit 1; }
rm -rf "$out-modroot"; "${M[@]}" INSTALL_MOD_PATH="$out-modroot/usr" INSTALL_MOD_STRIP=1 modules_install >> "$out.log" 2>&1
V=$("${M[@]}" kernelrelease); rm -f "$out-modroot/usr/lib/modules/$V"/{build,source}
s=$(stat -c %s "$out/arch/arm64/boot/Image"); echo "$V  Image $s bytes  modules $(du -sh "$out-modroot" | cut -f1)"
