#!/usr/bin/python3 -I
"""sleep-power.py <log> <seconds asleep> <settle seconds> <config>... : what draws power in s2idle, one part at a time.

For each config: take its parts off, sleep with an RTC alarm, note the battery charge right before and after, put them
back. Configs: base (nothing off), wifi, usb, input, scp, all. Run as root, on battery, nothing plugged in, through
systemd-run (Wi-Fi goes away). A round that wakes early is repeated, up to twice. The gauge counts whole mAh, so use 2400 s or more for numbers; short runs only show that
every part comes back. Stops below 30 % or when a charger is connected. The unit
quigon-stay-awake blocks every other sleep; it is let go only for the test's own ones and stays on at the end."""
import glob, os, signal, subprocess, sys, time
log, secs, settle, configs = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4:]
B = glob.glob("/sys/class/power_supply/sbs-*")[0] + "/"; PCIE = "112f0000.pcie"
HOSTS = "11200000.usb 11210000.usb 11220000.usb 11260000.usb 11270000.usb".split()
HID = [("i2c_hid_of", "4-0038"), ("i2c_hid_of_elan", "2-0024")]  # touchpad, touchscreen
rd = lambda p: open(p).read().strip()
def say(*a):
    with open(log, "a") as f: print(time.strftime("%T"), *a, file=f); f.flush(); os.fsync(f.fileno())
def sh(*a):
    r = subprocess.run(a, capture_output=True, text=True, timeout=60)
    if r.returncode: say("  FAILED:", *a, r.stderr.strip()[:200])
def bind(bus, drv, dev, on):
    d = f"/sys/bus/{bus}/drivers/{drv}"
    if os.path.exists(f"{d}/{dev}") == on: return
    try: open(f"{d}/{'bind' if on else 'unbind'}", "w").write(dev)
    except OSError as e: say("  FAILED:", drv, dev, "bind" if on else "unbind", e)
def wifi(on):
    # the host is only unbound: unloading its module leaves a dangling irq (see hibernate-detach)
    if on: bind("platform", "mtk-pcie-gen3", PCIE, True); sh("modprobe", "mt7921e")
    else: sh("modprobe", "-r", "mt7921e"); bind("platform", "mtk-pcie-gen3", PCIE, False)
def usb(on):
    for h in HOSTS: bind("platform", "xhci-mtk", h, on)
def inp(on):
    for drv, dev in HID: bind("i2c", drv, dev, on)
def scp(on):
    if on: sh("modprobe", "mtk_scp"); sh("modprobe", "mtk_vcodec_dec_hw"); sh("/usr/local/libexec/quigon/vdec-clock-restore")
    else:
        for m in "mtk_vcodec_dec_hw", "mtk_vcodec_dbgfs", "mtk_scp":
            if os.path.exists("/sys/module/" + m): sh("modprobe", "-r", m)
def lock(on):
    # logind refuses a lock while it is still finishing a resume, and systemd-run doesn't notice: check and try again
    U = "quigon-stay-awake"
    for _ in range(30):
        subprocess.run(["systemctl", "stop", U], capture_output=True)
        if not on: return
        subprocess.run(["systemd-run", "--unit=" + U, "--collect", "systemd-inhibit", "--what=sleep:idle:handle-lid-switch", "--mode=block",
                        "--who=sleep-power", "--why=sleep power test", "sleep", "10h"], capture_output=True)
        time.sleep(1)
        if "sleep-power " in subprocess.run(["systemd-inhibit", "--list", "--no-pager"], capture_output=True, text=True).stdout: return
    say("  FAILED: no lock against other sleeps")
PARTS = {"base": [], "wifi": [wifi], "usb": [usb], "input": [inp], "scp": [scp], "all": [usb, wifi, scp, inp]}
def present():
    return {"wlan": len(glob.glob("/sys/class/net/wl*")), "usb": len([d for d in glob.glob("/sys/bus/usb/devices/*") if ":" not in d]),
            "hid": len(glob.glob("/sys/bus/hid/devices/*")), "video": len(glob.glob("/dev/video*"))}
def restore():
    for p in PARTS["all"]: p(True)
irqs = lambda: {f[0] + " " + f[-1]: sum(int(x) for x in f[1:9] if x.isdigit()) for f in (l.split() for l in open("/proc/interrupts").readlines()[1:])}
stat = lambda n: int(rd("/sys/power/suspend_stats/" + n))
asleep = lambda: time.clock_gettime(time.CLOCK_BOOTTIME) - time.clock_gettime(time.CLOCK_MONOTONIC)
mah = lambda: int(rd(B + "charge_now")) / 1000
def one(c):
    for p in PARTS[c]: p(False)
    time.sleep(settle)
    s, f, z, i = stat("success"), stat("fail"), asleep(), irqs()
    sh("rtcwake", "-m", "no", "-s", str(secs)); q0, v0 = mah(), int(rd(B + "voltage_now")) / 1e6
    t = time.monotonic(); lock(False)
    try:
        sh("systemctl", "suspend")
        while stat("success") == s and stat("fail") == f and time.monotonic() - t < 40: time.sleep(.2)
        q1, z = mah(), asleep() - z; j = irqs()
    finally: lock(True)
    if stat("success") == s: say(f"{c}: DID NOT SLEEP"); return False
    ma = (q0 - q1) / z * 3600 if z > 1 else 0
    top = sorted(((j[k] - i.get(k, 0), k) for k in j), reverse=True)[:5]
    say(f"{c}: asleep {z:.0f} of {secs} s, {q0:.0f} -> {q1:.0f} mAh = {ma:.1f} mA, {ma * v0 / 1000:.3f} W" + ("  WOKE EARLY" if z < secs * .9 else ""))
    say("  interrupts:", ", ".join(f"{k} {n}" for n, k in top))
    return z >= secs * .9
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
want = present(); lock(True); say("== start", secs, "s", *configs, want)
try:
    for c in configs:
        # someone touched the machine: give them time to finish, then do the round again
        for again in range(3):
            if int(rd(B + "capacity")) < 30 or rd(B + "status") != "Discharging": sys.exit(say("stop: battery", rd(B + "capacity"), rd(B + "status")))
            try: ok = one(c)
            finally: restore()
            for _ in range(40):
                if present() == want: break
                time.sleep(.5)
            say("  back:", "ok" if present() == want else f"MISSING {present()} want {want}")
            # awake with Wi-Fi for a while between rounds, to look at the log over the network
            time.sleep(settle if ok else 6 * settle)
            if ok: break
finally: say("== end")
