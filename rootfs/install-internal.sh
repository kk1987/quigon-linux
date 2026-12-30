#!/bin/bash
# install-internal.sh <internal.kpart>: put the system that runs from the USB stick on the internal disk, next to ChromeOS.
# Run as root ON THE CHROMEBOOK, booted from the stick. ERASES ChromeOS's STATE (local data); the other ChromeOS partitions stay.
#   1 STATE   shrunk to 24 GiB, its start zeroed: ChromeOS makes a new one at its next boot
#   6 KERN-C  32 MiB, <internal.kpart> (pack.sh with ROOTOFF=1), one try: when Linux does not come up, the next boot is ChromeOS
#  15 KERN-D  32 MiB, new and empty: the test slot of quigon-kernel
#   7 ROOT-C  the rest up to MINIOS-B, btrfs with subvolumes for /, /home, /var/log, the package cache and snapshots
# Refuses to run unless the partitions have the stock sizes and places of the 128 GB model (the only one tested); the
# partition GUIDs and the boot flags may differ.
set -euo pipefail
D=/dev/sda; K=${1:?internal.kpart}; STOCK=e25e76b1430159a7fd707ead5c197ddda20ce9a67dee7298b4a62dcbfcbcb700
S1=2165248 N1=$((24 << 18)) N6=$((64 << 8)); S6=$((S1 + N1)); S7=$((S6 + N6)); N7=$((31223802 - S7))     # 4 KiB sectors
die() { echo "$*" >&2; exit 1; }
[[ $EUID == 0 && -s $K ]] || die "run as root with the kernel file"
[[ $(cat /sys/block/sda/removable) == 0 && $(readlink -f /sys/block/sda) == *ufshci* ]] || die "$D is not the internal UFS"
[[ $(sfdisk -d $D | sed -E '/^label-id/d; s/, uuid=[^,]*//; s/, attrs=.*//' | sha256sum | cut -d' ' -f1) == "$STOCK" ]] || die "$D does not have the stock partition table"
! findmnt -rn -o SOURCE | grep -q "^$D" || die "$D is in use"
[[ $(findmnt -no SOURCE /) == /dev/sdb* ]] || die "not running from the stick"
futility vbutil_kernel --verify "$K" | grep -q 'PARTNROFF=1 ' || die "$K does not look for its root in the next partition"

echo "== partitions"
cgpt add -i 1 -b $S1 -s $N1 $D
cgpt add -i 6 -b $S6 -s $((N6 / 2)) -P 0 -T 0 -S 0 $D
cgpt add -i 15 -b $((S6 + N6 / 2)) -s $((N6 / 2)) -t kernel -l KERN-D -P 0 -T 0 -S 0 $D      # the test slot, see quigon-kernel
cgpt add -i 7 -b $S7 -s $N7 $D
blockdev --rereadpt $D; udevadm settle
for p in 1:$N1 6:$((N6 / 2)) 7:$N7 15:$((N6 / 2)); do [[ $(blockdev --getsize64 $D${p%:*}) == $((${p#*:} * 4096)) ]] || die "partition ${p%:*} has the wrong size"; done
dd if=/dev/zero of=${D}1 bs=1M count=64 oflag=direct conv=fsync status=none

echo "== filesystem"
mkfs.btrfs -qf -L QUIGON ${D}7
M=$(mktemp -d) SRC=$(mktemp -d)
trap 'umount -R "$M" "$SRC" 2>/dev/null || true; rmdir "$M" "$SRC"' EXIT
mount ${D}7 "$M"
for v in @ @home @log @pkg @snapshots; do btrfs -q subvolume create "$M/$v"; done
chmod 750 "$M/@snapshots"; btrfs subvolume set-default "$M/@"; umount "$M"
o=noatime,compress=zstd:1
mount -o $o,subvol=/@ ${D}7 "$M"; mkdir -p "$M"/{home,var/log,var/cache/pacman/pkg,.snapshots}
mount -o $o,subvol=/@home ${D}7 "$M/home"; mount -o $o,subvol=/@log ${D}7 "$M/var/log"; mount -o $o,subvol=/@pkg ${D}7 "$M/var/cache/pacman/pkg"
mount --bind / "$SRC"          # without /proc, /run and the other mounts

echo "== copy"
rsync -aHAX --exclude=/root/*.kpart --exclude=/root/install-internal.sh --exclude=/tmp/* --exclude=/var/tmp/* "$SRC/" "$M/"

echo "== settings"
U=$(blkid -s UUID -o value ${D}7)
{ for v in "@ /" "@home /home" "@log /var/log" "@pkg /var/cache/pacman/pkg" "@snapshots /.snapshots"; do
  echo "UUID=$U ${v#* } btrfs $o,subvol=/${v% *} 0 0"; done; } > "$M/etc/fstab"
# on the stick this is the mount point under a tmpfs, owned by root: KDE could not write its caches (empty app menu)
install -d -m 700 -o 1000 -g 1000 "$M$(getent passwd 1000 | cut -d: -f6)/.cache"
rm -f "$M/etc/systemd/journald.conf.d/usb.conf"
systemctl --root="$M" -q unmask suspend.target sleep.target hibernate.target
rm -f "$M/etc/machine-id" "$M/var/lib/dbus/machine-id"; systemd-machine-id-setup --root="$M"
umount -R "$M"; umount "$SRC"; sync

echo "== kernel"
dd if="$K" of=${D}6 bs=1M oflag=direct conv=fsync status=none
cmp -n "$(stat -c %s "$K")" "$K" ${D}6
cgpt add -i 6 -P 3 -T 1 -S 0 $D
cgpt show $D | grep -A4 -E 'KERN-|STATE|ROOT-C'
echo "installed; one try for Linux"
