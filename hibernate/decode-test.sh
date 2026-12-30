#!/bin/bash
# decode-test.sh <dir> <label> <step>... : what breaks the video decoder after a hibernation. Root, through systemd-run.
#   dec     decode 2 s of 1080p H.264 on the hardware, compare with software
#   hib     real hibernation with automatic reboot; the decoder is not loaded afterwards     off  the same with power off
#   load    load the decoder driver      clk  vdec-clock-restore      regs  save the clock registers (always-on blocks only)
#   s2idle  sleep 15 s through systemd    bus  vdec-bus-unblock
#   safedec  dec, but only when the bus protection is open
#   nohook  no vdec-bus-unblock after s2idle until the test ends, and log how long each device takes to sleep
#   unload  remove the decoder driver    <n>  sleep n seconds    gce  bind the media GCE's driver again, which sets it up
# Every step is synced to disk. When the decoder hangs it saves the kernel log and reboots, before the machine freezes.
d=$1 l=$2; shift 2; here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$d"; log=$d/$l.log; exec >> "$log" 2>&1
say() { echo "$(date +%T) $*"; sync "$log"; }
r=0; trap 'rm -f /run/quigon-no-vdec-bus; echo 0 > /sys/power/pm_print_times; echo 0 > /sys/power/pm_debug_messages' EXIT
regs() { r=$((r + 1)); python3 -I - > "$d/$l.regs$r" <<'P'
import mmap, os
f = os.open("/dev/mem", os.O_RDONLY | os.O_SYNC)
def dump(n, a, lo, hi):
    m = memoryview(mmap.mmap(f, 0x1000, prot=mmap.PROT_READ, offset=a)).cast("I")
    for o in range(lo, hi, 4): print(n, f"{o:03x} {m[o // 4]:08x}")
    return m
dump("topckgen", 0x10000000, 0, 0x300); dump("apmixedsys", 0x1000C000, 0, 0x500); dump("vlpckgen", 0x1C012000, 0, 0x200)
dump("infra_ao", 0x10001000, 0, 0x100); dump("infra_prot", 0x10001000, 0xC00, 0xD00); dump("scpsys", 0x1C001000, 0xE00, 0xF80)
mm = dump("mminfra", 0x1E800000, 0x100, 0x120); dump("smi_common", 0x1E801000, 0x100, 0x500); dump("iommu", 0x1E802000, 0, 0x120)     # powered while the display is on
if not mm[0x100 // 4] >> 1 & 1: dump("gce_m", 0x1E990000, 0x30, 0x4C)      # only with its clock on, or the bus hangs
P
cat /sys/kernel/debug/pm_genpd/pm_genpd_summary > "$d/$l.genpd$r"; say "protection $(awk '$1=="infra_prot" && $2=="c10"{print $3}' "$d/$l.regs$r"), rejected: $(for g in vde0 ven0 disp mm-infra; do awk -v g=$g '$1=="S0"{printf "%s %s (off %s)  ", g, $4, $3}' /sys/kernel/debug/pm_genpd/$g/idle_states; done)"; say "regs -> $l.regs$r, vdec_sel $(awk '$1=="topckgen" && $2=="0c0"{print $3}' "$d/$l.regs$r"), kernel thinks $(cat /sys/kernel/debug/clk/vdec_sel/clk_rate) Hz, enabled $(cat /sys/kernel/debug/clk/vdec_sel/clk_enable_count)"; }
dec() { local a b t; t=$(date +%s%N); mark=$(date +%s)
  rm -f "$d/hw.md5"; timeout -s KILL 20 ffmpeg -y -loglevel error -init_hw_device vaapi=va:/dev/dri/renderD128 -hwaccel vaapi -hwaccel_device va \
    -hwaccel_output_format vaapi -i "$d/clip.mp4" -vf hwdownload,format=nv12,format=yuv420p -f framemd5 "$d/hw.md5" 2> "$d/ff.err" < /dev/null
  a=$(paste -d' ' <(grep -v '^#' "$d/hw.md5" | awk -F, '{print $NF}') <(grep -v '^#' "$d/sw.md5" | awk -F, '{print $NF}') | awk '$1==$2' | wc -l); b=$(grep -vc '^#' "$d/sw.md5")
  if journalctl -k -q --no-pager -o cat --since "@$mark" | grep -qE "decoder hung|dec timeout"; then
    say "dec: HUNG, $a of $b frames"; dmesg > "$d/$l.dmesg"; regs; journalctl --sync; sync; say "rebooting"; systemctl reboot; sleep 60; fi
  say "dec: $a of $b frames identical, $((b * 1000000000 / ($(date +%s%N) - t))) fps with download"; }
[[ -s $d/clip.mp4 ]] || ffmpeg -loglevel error -f lavfi -i testsrc2=size=1920x1080:rate=60,format=yuv420p -t 2 -c:v libx264 -profile:v high -preset veryfast -bf 2 "$d/clip.mp4" < /dev/null
[[ -s $d/sw.md5 ]] || ffmpeg -loglevel error -i "$d/clip.mp4" -pix_fmt yuv420p -f framemd5 "$d/sw.md5" < /dev/null
say "== $l on $(uname -r): $*"
for s; do case $s in
  dec|regs) $s ;;
  hib|off) say "hibernating"; bash "$here/hibernate.sh" "$log" $([[ $s == hib ]] && echo reboot || echo shutdown); say "back"; grep -q "FAILED to hib" "$log" && exit 1 ;;
  load) modprobe mtk_vcodec_dec_hw; sleep 1; say "loaded: $(grep -c vcodec_dec /proc/modules) modules" ;;
  unload) modprobe -r mtk_vcodec_dec_hw; say "unloaded" ;;
  clk) say "clk: $(/usr/local/libexec/quigon/vdec-clock-restore) rc=$?" ;;
  s2idle) n=$(</sys/power/suspend_stats/success); rtcwake -m no -s 15 > /dev/null; systemctl suspend; for i in {1..40}; do sleep 1; (($(</sys/power/suspend_stats/success) > n)) && break; done; sleep 3; say "s2idle: slept $(($(</sys/power/suspend_stats/success) - n)) time(s)" ;;
  safedec) regs; if (( 0x$(awk '$1=="infra_prot" && $2=="c10"{print $3}' "$d/$l.regs$r") & 0x101000 )); then say "protected: not decoding"; else dec; fi ;;
  nohook) touch /run/quigon-no-vdec-bus; echo 1 > /sys/power/pm_print_times; echo 1 > /sys/power/pm_debug_messages; say "no hook" ;;
  bus) say "bus: $(/usr/local/libexec/quigon/vdec-bus-unblock) rc=$?" ;;
  gce) g=/sys/bus/platform/drivers/mtk_cmdq; echo 1e990000.mailbox > $g/unbind; echo 1e990000.mailbox > $g/bind; say "gce: rebound, $(ls -d $g/1e990000.mailbox)" ;;
  [0-9]*) sleep "$s" ;;
esac; done; dmesg > "$d/$l.dmesg"; say "== done"
