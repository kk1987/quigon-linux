#!/bin/bash
# check.sh <outdir>: what this kernel found, one sorted file, to diff between kernels:  check.sh d; diff d/kk1.txt d/kk2.txt
# Read-only, a few seconds. Also saves dmesg. It shows that devices are there, not that they work.
d=${1:?outdir}; mkdir -p "$d"; v=$(uname -r); v=${v##*quigon-}; v=${v%+}; o=$d/$v.txt
{ for b in platform i2c spi usb pci mmc scsi; do for x in /sys/bus/$b/devices/*; do [[ -e $x/driver ]] && echo "driver $b $(basename "$x") $(basename "$(readlink -f "$x/driver")")"; done; done
  for x in /sys/bus/platform/devices/*; do [[ -e $x/driver || ! -e $x/of_node/compatible ]] || echo "no-driver $(basename "$x")"; done
  sudo cat /sys/kernel/debug/devices_deferred | sed 's/^/deferred /'
  for x in /sys/class/drm/card*-*; do echo "drm ${x##*/card?-} $(<"$x/status")"; done
  for x in /sys/class/video4linux/*; do echo "video $(<"$x/name")"; done
  for x in /sys/class/{net,backlight,leds,power_supply,rfkill,watchdog,rtc,hwmon,thermal}/*; do n=$(cat "$x"/{name,type} 2>/dev/null | head -1); echo "class $(basename "$(dirname "$x")") ${n:-${x##*/}}"; done
  for x in /sys/class/input/event*/device/name; do echo "input $(<"$x")"; done
  sed 's/^/sound /' /proc/asound/pcm; echo "sleep $(</sys/power/state) / $(</sys/power/mem_sleep) / $(</sys/power/disk)"
  for x in /sys/devices/system/cpu/cpufreq/policy*; do echo "cpufreq ${x##*/} $(<"$x/scaling_driver") $(<"$x/cpuinfo_max_freq")"; done
  for x in /sys/class/devfreq/*; do echo "devfreq ${x##*/} $(<"$x/max_freq")"; done
  systemctl --failed --no-legend --plain | sed 's/^/failed-unit /'; } 2>/dev/null | sed -E 's/usb[0-9]+|[0-9]+-[0-9.]+:?[0-9.]*/&/' | sort -u > "$o"
sudo dmesg > "$d/$v.dmesg"; echo "$o: $(wc -l < "$o") lines; dmesg errors:"; sudo dmesg -l err,crit,alert,emerg | sed 's/^\[[^]]*\] //' | sort | uniq -c | sort -rn | cut -c1-170 | head -40
