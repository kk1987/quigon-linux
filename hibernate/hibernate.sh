#!/bin/bash
# hibernate.sh <log> reboot|shutdown: a real hibernation, from the swap file. "reboot" resets the SoC after writing the
# image and comes back by itself; "shutdown" powers off, press the power button to resume. Needs resume= on KERN-C.
exec >> "$1" 2>&1; say() { echo "$(date +%T) $*"; sync; }
grep -q ' resume=' /proc/cmdline || echo "note: this boot has no resume= (fine if KERN-C has it by now)"
sleep 5; say "== hibernate mode=$2 boot=$(cat /proc/sys/kernel/random/boot_id)"
swapon --show=NAME --noheadings | grep -q /swap/swapfile || swapon -p 0 /swap/swapfile
btrfs inspect-internal map-swapfile -r /swap/swapfile > /sys/power/resume_offset; stat -Lc %Hr:%Lr /dev/disk/by-partlabel/ROOT-C > /sys/power/resume
[ "$(cat /sys/power/resume)" != 0:0 ] || { say "no resume device"; echo "== end"; exit 1; }   # 0:0 makes the kernel pick zram
/usr/local/libexec/quigon/hibernate-detach unload; echo "$2" > /sys/power/disk; say "writing the image"
if echo disk > /sys/power/state; then say "RESUMED"; else say "FAILED to hibernate"; fi
/usr/local/libexec/quigon/hibernate-detach load; dmesg > "$1.dmesg"; say "== end"
