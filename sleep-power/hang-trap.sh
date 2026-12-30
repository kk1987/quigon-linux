#!/bin/bash
# hang-trap.sh: catch a hang in sleep without the SuzyQ. Root.
#   run <minutes> [what]    arm, sleep that long, log what happened, disarm. what: noucsi  without the USB-C driver
#                           nousb  without the two USB controllers nothing internal is on;  nousb0, nousb1  only one
#   arm | disarm | status   the trap alone, for a sleep you start yourself
#   collect                 right after a reset: save the dead kernel's log and the EC's
# How: the EC times the SoC when it leaves sleep. If the kernel does not report its resume within 50 s, the EC wakes it
# once more and then resets it (chipset_reset(), what "apreset" does on the SuzyQ). A warm reset keeps the RAM that
# pstore uses; holding the power button does not. By hand, the same reset is Alt + volume up + R.
# It cannot see a SoC that stays in S3: open the lid or press a key, so that it wakes up and the timer starts.
set -u; here=$(cd "$(dirname "$0")" && pwd)
(( EUID == 0 )) || { echo "run it with sudo"; exit 1; }
u=${SUDO_USER:-root}; d=$(getent passwd "$u" | cut -d: -f6)/.local/state/quigon-kernel/hang
ec=/sys/kernel/debug/cros_ec; con=/sys/module/printk/parameters/console_suspend; drv=/sys/bus/platform/drivers/cros_ec_ucsi
install -d -o "$u" -g "$u" "$d"
# pstore gets what the console gets: all levels while armed (loglevel=6 hides the PM messages). Not on the serial port,
# which would take half a minute for them.
lvl=/proc/sys/kernel/printk; tty=/sys/class/tty/ttyS0/console
put() { [[ -w $2 ]] || { echo "cannot write $2"; return 1; }; echo "$1" > "$2"; }
arm() { put 50000 $ec/suspend_timeout_ms && put N $tty && put 8 $lvl && put N $con && put 1 /sys/power/pm_debug_messages && put 1 /sys/power/pm_print_times; }
disarm() { put 65535 $ec/suspend_timeout_ms; put Y $con; put 0 /sys/power/pm_debug_messages; put 0 /sys/power/pm_print_times; put 6 $lvl; put Y $tty; }
status() { echo "EC timeout $(<$ec/suspend_timeout_ms) ms (65535 = off), console_suspend $(<$con), loglevel $(cut -f1 $lvl), serial console $(<$tty), pm_debug $(</sys/power/pm_debug_messages), battery $(cat /sys/class/power_supply/sbs-*/status), USB-C driver $(ls $drv | grep -c '^cros_ec_ucsi\.')"; }
eclog() { timeout 3 cat $ec/console_log; }
own() { chown -R "$u:" "$d"; sync; }
case ${1:-} in
  arm) arm; status ;;
  disarm) disarm; status ;;
  status) status ;;
  collect) o=$d/$(date +%m%d-%H%M%S)-dead; mkdir -p "$o"; eclog > "$o/ec.log"; cp /sys/fs/pstore/* "$o/" 2>/dev/null; cp /sys/firmware/log "$o/firmware.log" 2>/dev/null
    own; ls -l "$o"; [[ -e $o/console-ramoops-0 ]] && tail -n 40 "$o/console-ramoops-0" || echo "no kernel log in pstore: the RAM lost power" ;;
  run) m=${2:?minutes}; [[ $m =~ ^[0-9]+$ ]] && (( m > 0 )) || { echo "minutes?"; exit 1; }
    x=/sys/bus/platform/drivers/xhci-mtk; off=()
    case ${3:-} in "") ;; noucsi) off=("$drv/$(ls $drv | grep '^cros_ec_ucsi\.')") ;; nousb) off=($x/11200000.usb $x/11210000.usb) ;;
      nousb0) off=($x/11200000.usb) ;; nousb1) off=($x/11210000.usb) ;; *) echo "what is $3?"; exit 1 ;; esac
    l=$d/$(date +%m%d-%H%M%S)-${m}min${3:+-$3}
    back() { disarm; for i in "${off[@]}"; do [[ -e $i ]] || echo "${i##*/}" > "${i%/*}/bind"; done; own; }
    trap back EXIT
    for i in "${off[@]}"; do echo "${i##*/}" > "${i%/*}/unbind"; echo "off: ${i##*/}"; done
    arm || exit 1; { status; cat /proc/interrupts; } > "$l.before"; own
    n=$(</sys/power/suspend_stats/success); t=$(date +%s); rtcwake -m no -s $((m * 60)) > /dev/null || exit 1
    echo "sleeping $m min: $(status)"; systemctl suspend
    until (( $(</sys/power/suspend_stats/success) > n )); do sleep 1; (( $(date +%s) - t < m * 60 + 120 )) || { echo "it did not sleep"; break; }; done
    sleep 3; { status; cat /proc/interrupts; } > "$l.after"; eclog > "$l.ec"; journalctl -k -q --no-pager -o short-monotonic --since "@$t" > "$l.dmesg"
    echo "woke after $(($(date +%s) - t)) s, log $l.*"
    python3 -I "$here/spm-wake.py" > "$l.spm"
    # the kernel's clock stops while the SoC sleeps; its log buffer holds about 1430 of the lines counted here
    echo "SoC sleeps logged: $(grep -c "Timekeeping suspended" "$l.dmesg"), awake for $(awk -F'[][]' '/PM: suspend entry/{a=$2} /resume from suspend-to-idle/{b=$2} END{printf "%.1f", b-a}' "$l.dmesg") s of it"
    grep -E "Triggering wakeup" "$l.dmesg"; head -n 3 "$l.spm"
    echo "EC sleeps in its log: $(grep -c "S0->S3" "$l.ec")" ;;
  *) sed -n '2,10p' "$0"; exit 1 ;;
esac
