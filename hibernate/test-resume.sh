#!/bin/bash
# test-resume.sh <log>: write the image to the swap file (swapon it first) and resume from it without powering off
exec >> "$1" 2>&1; sleep 4; echo "== test_resume $(date +%T)"
off=$(btrfs inspect-internal map-swapfile -r /swap/swapfile); dev=$(stat -Lc %Hr:%Lr /dev/disk/by-partlabel/ROOT-C)
/usr/local/libexec/quigon/hibernate-detach unload
echo $off > /sys/power/resume_offset; echo $dev > /sys/power/resume; echo "resume $(cat /sys/power/resume) offset $(cat /sys/power/resume_offset)"
echo test_resume > /sys/power/disk; cat /sys/power/disk; sync
s=$(date +%s); if echo disk > /sys/power/state; then echo "returned ok after $(($(date +%s)-s))s"; else echo "FAILED"; fi
echo shutdown > /sys/power/disk; /usr/local/libexec/quigon/hibernate-detach load; echo "== end"; sync
