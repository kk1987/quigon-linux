#!/bin/bash
# Build the quigon root filesystem in a directory on another Arch Linux ARM machine (arm64, so the chroot runs natively;
# the mirror list and the locale are taken from it). Run with sudo.
#   mkrootfs.sh <dir> <ssh public key file>
#   NEWUSER=arch TIMEZONE=UTC   the user to make and its time zone, these are the defaults
# No password is set: the user is locked until "passwd <user>" in the chroot. The key gets into both the user and root, and
# the user has sudo WITHOUT a password. Set one and edit /etc/sudoers.d/10-wheel if you do not want that.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); R=${1:?dir}; key=${2:?key file} NEWUSER=${NEWUSER:-arch} TIMEZONE=${TIMEZONE:-UTC}
[[ $EUID == 0 ]] || { echo "run with sudo"; exit 1; }
[[ ! -e $R/etc/passwd ]] || { echo "$R already has a system"; exit 1; }
install -d -m 755 "$R"
# mkinitcpio must not run for this machine's kernel: ours goes in later (../kernel)
mapfile -t pk < <(tr ' ' '\n' < "$here/packages.txt" | grep .)
pacstrap -C "$here/pacman.conf" -M "$R" "${pk[@]}" --noconfirm
install -m 644 "$here/pacman.conf" "$R/etc/pacman.conf"; install -m 644 /etc/pacman.d/mirrorlist "$R/etc/pacman.d/mirrorlist"
echo quigon > "$R/etc/hostname"
ln -sf ../usr/share/zoneinfo/$TIMEZONE "$R/etc/localtime"
install -m 644 /etc/locale.gen /etc/locale.conf "$R/etc/"
[[ -f /etc/vconsole.conf ]] && install -m 644 /etc/vconsole.conf "$R/etc/"
install -d "$R/etc/systemd"; printf '[zram0]\nzram-size = ram\ncompression-algorithm = lz4\n' > "$R/etc/systemd/zram-generator.conf"
echo '%wheel ALL=(ALL:ALL) NOPASSWD: ALL' > "$R/etc/sudoers.d/10-wheel"; chmod 440 "$R/etc/sudoers.d/10-wheel"
arch-chroot "$R" /bin/bash -e -s "$NEWUSER" <<'C'
pacman-key --init; pacman-key --populate archlinuxarm omarchy
locale-gen
useradd -m -u 1000 -G wheel "$1"
systemctl enable NetworkManager bluetooth sshd systemd-timesyncd plasmalogin fstrim.timer keyd tlp serial-getty@ttyS0
C
install -d -m 700 "$R/root/.ssh"; install -m 600 "$key" "$R/root/.ssh/authorized_keys"
install -d -m 700 -o 1000 -g 1000 "$R/home/$NEWUSER/.ssh"; install -m 600 -o 1000 -g 1000 "$key" "$R/home/$NEWUSER/.ssh/authorized_keys"
rm -rf "$R"/var/cache/pacman/pkg/*
: > "$R/etc/machine-id"
echo "done: $(du -sh "$R" | cut -f1)"
