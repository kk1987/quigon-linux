#!/bin/bash
# mkusb.sh image         build $W/usb.img (GPT, signed kernel, btrfs root) on the local disk. Run with sudo.
# mkusb.sh /dev/sdX      write the image to a removable USB disk, erasing it. Run with sudo.
#   1 KERN-A  64 MiB, signed kernel   2 KERN-B  64 MiB, spare   3 ROOT  btrfs (zstd), subvolume @, grown on first boot
# In two steps because cheap sticks take small random writes at 0.2 MB/s (Netac OnlyDisk) but sequential ones at ~10 MB/s.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); T=${1:?image or /dev/sdX}; W=${W:-$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)/code/quigon-kernel}; R=$W/rootfs I=$W/usb.img
MR=$W/${O:-build}-modroot     # O= as for build.sh
[[ $EUID == 0 ]] || { echo "run with sudo"; exit 1; }
if [[ $T != image ]]; then
  n=$(basename "$T")
  [[ $(cat /sys/block/$n/removable) == 1 && $(readlink -f /sys/block/$n) == */usb* ]] || { echo "$T is not a removable USB disk"; exit 1; }
  for p in "$T"?*; do if findmnt -n "$p" > /dev/null; then umount "$p"; fi; done
  dd if="$I" of="$T" bs=4M oflag=direct status=none; sync
  cmp -n "$(stat -c %s "$I")" "$I" "$T" && echo "written and verified"
  # the second GPT and ROOT go to the end of the disk (cgpt cannot: it keeps the image's last usable sector)
  sfdisk -q --relocate gpt-bak-std "$T"; echo ', +' | sfdisk -q -N 3 "$T"; udevadm settle
  cgpt show "$T"; exit
fi
[[ -f $W/usb.kpart && -d $MR/usr/lib/modules && -f $R/etc/machine-id ]] || { echo "kernel, modules or rootfs missing"; exit 1; }
rm -f "$I"; truncate -s 5G "$I"; s=$(($(stat -c %s "$I") / 512))
cgpt create "$I"; cgpt boot -p "$I" > /dev/null
cgpt add -i 1 -t kernel -b 8192   -s 131072 -l KERN-A -P 10 -T 5 -S 1 "$I"
cgpt add -i 2 -t kernel -b 139264 -s 131072 -l KERN-B -P 0 -T 0 -S 0 "$I"
cgpt add -i 3 -t data   -b 270336 -s $((s - 270336 - 2048)) -l ROOT "$I"
L=$(losetup -fP --show "$I"); M=$(mktemp -d)
trap 'umount -R "$M" 2>/dev/null || true; rmdir "$M"; losetup -d "$L"' EXIT
udevadm settle
dd if="$W/usb.kpart" of="${L}p1" bs=1M conv=fsync status=none
mkfs.btrfs -qf -L QUIGON-USB "${L}p3"
mount "${L}p3" "$M"; btrfs -q subvolume create "$M/@"; btrfs subvolume set-default "$M/@"; umount "$M"
mount -o compress-force=zstd:9,noatime "${L}p3" "$M"
rsync -aHAX --exclude=/dev/* --exclude=/proc/* --exclude=/sys/* --exclude=/run/* --exclude=/tmp/* "$R/" "$M/"
rsync -a --chown=root:root "$here/overlay/" "$M/"
rsync -a --chown=root:root "$MR/usr/lib/modules/" "$M/usr/lib/modules/"
depmod -b "$M" "$(ls "$MR/usr/lib/modules")"
echo "UUID=$(blkid -s UUID -o value "${L}p3") / btrfs noatime,compress=zstd:3,commit=120,subvol=/@,x-systemd.growfs 0 0" > "$M/etc/fstab"
# few writes: the stick stalls on them
H=$(awk -F: '$3 == 1000 {print $6}' "$R/etc/passwd")
install -d -m 700 -o 1000 -g 1000 "$M$H/.cache"
echo "tmpfs $H/.cache tmpfs uid=1000,gid=1000,mode=700,size=1G 0 0" >> "$M/etc/fstab"
install -d "$M/etc/systemd/journald.conf.d"; printf '[Journal]\nStorage=volatile\n' > "$M/etc/systemd/journald.conf.d/usb.conf"
systemctl --root="$M" -q enable quigon-ec-suspend-timeout.service quigon-fnlock-osd.service
# the stick may not be back in time after a resume
systemctl --root="$M" -q mask suspend.target sleep.target hibernate.target
umount "$M"; sync; cgpt show "$I"; du -h "$I"
