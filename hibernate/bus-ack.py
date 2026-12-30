#!/usr/bin/python3 -I
"""bus-ack.py awake | watch <seconds>: when does the hardware acknowledge the decoder's bus protection? Root.
awake: close and open each protection step of vde0 and ven0 by hand while both are idle, and time the acknowledge.
watch: sample the registers every ms and print every change; run it across a sleep, from a system unit."""
import mmap, os, sys, time
f = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
m = memoryview(mmap.mmap(f, 0x1000, offset=0x10001000)).cast("I")
now = time.monotonic
STEPS = [("vde0 STA_0", 0xC10, 1 << 20), ("vde0 STA_1", 0xC20, 1 << 13), ("ven0 STA_0", 0xC10, 1 << 12), ("ven0 STA_1", 0xC20, 1 << 12)]
def show(): return " ".join(f"{n}={'closed' if m[b // 4] & x else 'open'}/{'ack' if m[(b + 12) // 4] & x else '-'}" for n, b, x in STEPS)
if sys.argv[1] == "awake":
    for d in "1602e000.larb", "16025000.video-codec", "17010000.larb":
        s = open(f"/sys/bus/platform/devices/{d}/power/runtime_status").read().strip()
        if s != "suspended": sys.exit(f"{d} is {s}: not idle")
    if m[0xC10 // 4] & 0x101000 or m[0xC20 // 4] & 0x3000: sys.exit("already closed: " + show())
    for dom in STEPS[:2], STEPS[2:]:
        try:
            for n, b, x in dom:
                t = now(); m[(b + 4) // 4] = x
                while not m[(b + 12) // 4] & x and now() - t < 3: pass
                print(n, f"acknowledged after {(now() - t) * 1e6:.0f} us" if m[(b + 12) // 4] & x else "NO acknowledge in 3 s", flush=True)
        finally:
            for n, b, x in reversed(dom): m[(b + 8) // 4] = x
    print("opened again:", show())
else:
    end, last, prev = now() + float(sys.argv[2]), None, now()
    while now() < end:
        t, s = now(), show()
        if t - prev > .1: print(f"{t:.3f} (did not run for {t - prev:.3f} s of kernel time)", flush=True)
        if s != last: print(f"{t:.3f} {s}", flush=True); last = s
        prev = t; time.sleep(.001)
