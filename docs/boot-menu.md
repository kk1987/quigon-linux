# Boot menu

The firmware of this machine is coreboot with depthcharge. There is no EFI, so GRUB cannot be the boot loader. Relying on ChromeOS's partition priorities does not work well either: after each successful start ChromeOS runs `chromeos-setgoodkernel`, which moves its own kernel back to the top.

The firmware has a third way, the *alternate bootloader*: a payload in the writable `RW_LEGACY` area of the flash, listed in the developer warning screen. [`bootmenu/`](../bootmenu/) puts a depthcharge there that does one thing, it starts the kernel in KERN-C (partition 6), without looking at priorities and without writing to the partition table. If that fails it reboots into the menu.

| On the warning screen | Starts |
|---|---|
| nothing, for 2 seconds | Linux |
| Ctrl+L, or "Select alternate bootloader" | Linux |
| Ctrl+D, or "Boot from internal disk" | ChromeOS, or once the kernel in the [test slot](kernel.md#trying-a-new-kernel) |
| Ctrl+U | a USB stick |

## Developer mode and CCD

Linux itself only needs developer mode. The boot menu needs the flash to be written, which here is done from another computer through a SuzyQ cable and closed case debugging (CCD). Opening CCD clears the TPM and the user data, so do it first. The security chip is a Ti50.

1. Esc + Refresh + the power button on the side opens the recovery screen. Ctrl+D, confirm. From now on press Ctrl+D on the warning screen; space or enter would leave developer mode.
2. On the welcome screen, Ctrl+Alt+F2 (the second key of the top row), user `chronos`, no password.
3. `sudo gsctool -a -o`. When it asks for the power button, press it briefly each time. It takes about 5 minutes. Holding the button switches the machine off.
4. The machine reboots and has lost developer mode. Do step 1 again.
5. Connect the SuzyQ. Only one USB-C port answers, with the plug in one orientation only. [`scripts/suzyq.sh`](../scripts/suzyq.sh) `list` shows the consoles. In the GSC console `ccd` should say `State: Opened`; then `ccd reset factory` sets every capability to `Always` and turns the hardware write protection off for good.

`ccd reset` and `wp follow_batt_pres atboot` undo step 5. `AllowUnverifiedRo` must be `Always` before you change anything in the read-only half of the flash, the GBB flags included, or the Ti50 will not let the machine start.

Google's documentation: [Case Closed Debugging](https://chromium.googlesource.com/chromiumos/platform/ec/+/gsc_utils/docs/case_closed_debugging_gsc.md). More on the SuzyQ and this board: [zoan37's notes](https://github.com/zoan37/lenovo-slim3-chromebook-omarchy/blob/main/notes/suzyq-20261010.md).

## Installing the entry

Read the flash first, twice, and keep the file. **It contains this machine's HWID and VPD: never write another machine's image**, and do not publish it.

```sh
P=raiden_debug_spi:target=AP
sudo flashrom -p $P -r stock.bin
sudo flashrom -p $P -r again.bin        # the two may differ in RW_ELOG only, the firmware's own log
```

Build on an arm64 machine, then pack twice. Every source is fetched at a fixed commit, from the branch `firmware-skywalker-16378.B`, and from main for the EC headers.

```sh
bootmenu/build.sh
bootmenu/pack.sh stock.bin step1.bin 0x99
bootmenu/pack.sh stock.bin step2.bin 0x499
```

The flags (GBB) are the sum of `0x1` short warning screen, `0x8` developer mode stays on, `0x10` USB boot always allowed, `0x80` alternate bootloader allowed and, in the second image only, `0x400` alternate bootloader is the default.

Write only the two regions that change. The machine is held in reset meanwhile and restarts by itself.

```sh
printf '00700000:007fffff RW_LEGACY\n003f3000:003f5eff GBB\n' > r.layout
sudo flashrom -p $P --wp-disable
sudo flashrom -p $P -l r.layout -i RW_LEGACY -i GBB -N -w step1.bin
sudo flashrom -p $P --wp-range=0x0,0x400000 --wp-enable
```

Read the flash back and compare. Then try Ctrl+L. When Linux starts that way, write `step2.bin` the same way and take KERN-C out of ChromeOS's list: `sudo cgpt add -i 6 -P 0 /dev/sda`.

These offsets are the ones of `Google_Obiwan.16378.292.0`. Check them against your image with `futility dump_fmap -p stock.bin`.

`pack.sh` removes `cros_allow_auto_update` from the area, so that ChromeOS's firmware updates leave it alone.

## When it goes wrong

- **The entry does not start Linux**: Ctrl+D is ChromeOS. In its developer shell, `cgpt add -i 6 -P 8 -S 1 /dev/sda` makes Ctrl+D start Linux without the entry.
- **The machine hangs at boot**: do not hold the power button, that clears the logs. Send `apreset` in the EC console, or press Alt + volume up + R (the letter). After the next start `/sys/firmware/log` has the firmware's log and `/sys/fs/pstore/console-ramoops-0` the dead kernel's.
- **A bad write**: over the SuzyQ, `sudo flashrom -p $P --wp-disable`, then `sudo flashrom -p $P -w stock.bin`. This works without a running system.

## What the patches do

- `depthcharge.patch`: the main function loads KERN-C and nothing else. It also takes over the display first. The firmware leaves the display engine running for an alternate bootloader, and Linux then died within a second of IOMMU faults.
- `coreboot.patch` (libpayload): cleans the data cache at the entry. The previous payload ran with caches on, and what it left behind hid what this one wrote.
- `vboot_reference.patch`: only partition 6 counts as a kernel, and the partition table is never written.

The payload is linked at `0xB1000000`, away from the running firmware's copy at `0xF1000000`.
