#!/usr/bin/env python3
"""spm-wake.py: what woke the SoC last and what asks to wake it now (MT8189 SPM). Root, read-only.
Register and bit names: TF-A plat/mediatek/drivers/spm/mt8189/{mt_spm_reg,pcm_def}.h. Only always-on blocks."""
import mmap, os
BITS = ("PCM_TIMER TWAM_PMSR_DVFSRC KP_IRQ APWDT APXGPT CONN2AP EINT CONN_WDT CCIF0 CCIF1 SSPM SCP VADSP PCM_WDT USB_CDSC "
        "USB_POWERDWN SBD_INTR UART SYS_TIMER EINT_SECURE AFE_IRQ THERM SYS_CIRQ MD2AP CSYSPWREQ MD_WDT AP2AP SEJ "
        "CPU_WAKEUP APUSYS PCIE_MAC MSDC").split()
REGS = [("last wake", 0x634), ("last wake misc", 0x63C), ("last sleep, 32 kHz ticks", 0x640), ("asking now", 0x800),
        ("asking now, ext", 0x804), ("masked off", 0x808), ("masked off, ext", 0x80C), ("MCU wake", 0x130), ("wake misc", 0x140)]
f = os.open("/dev/mem", os.O_RDONLY | os.O_SYNC)
def page(a): return memoryview(mmap.mmap(f, 0x1000, prot=mmap.PROT_READ, offset=a)).cast("I")
spm, peri = page(0x1C001000), page(0x11036000)
for n, o in REGS:
    v = spm[o // 4]
    print(f"{n:25} {v:08x}", " ".join(b for i, b in enumerate(BITS) if v >> i & 1) if o in (0x634, 0x800, 0x808) else "")
print("USB wake control         ", " ".join(f"{o:x}={peri[o // 4]:08x}" for o in range(0x210, 0x288, 4) if peri[o // 4]))
