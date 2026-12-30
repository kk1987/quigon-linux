# Kernel

Linux 7.4 with, in this order:

1. two patch series that were posted upstream but are not merged: [MT8189 clocks v6](https://patchwork.kernel.org/series/1158200/) and [Genio 520/720 EVK v3](https://patchwork.kernel.org/series/1172898/), which brings `mt8189.dtsi`;
2. zoan37's device trees and 24 patches (display, GPU, audio, video, sleep, HDMI, USB-C);
3. 6 patches by Permux;
4. [`mt8189-quigon-kk.dts`](../kernel/dts/mt8189-quigon-kk.dts), the device tree of this repository.

Three of the patches are skipped on 7.4, which has them already. `patch.sh` knows.

## Building

`fetch.sh` downloads the sources, about 1 GB, at the revisions the tested kernel was built from. `patch.sh v7.4` applies the patches, one commit each. `build.sh N` configures and builds `7.4.0-quigon-kkN`. `pack.sh` puts the kernel and the device tree into a FIT image and signs it with ChromeOS's public developer keys, which is what the firmware accepts in developer mode. The headers of the scripts describe the variables `W`, `S`, `O` and `ROOTOFF`.

The packages needed: `base-devel`, `bc`, `dtc`, `lz4`, `uboot-tools`, `vboot-utils`, `rsync`. There is no initramfs, the drivers for the disk and the filesystem are built in.

The configuration is put together from zoan37's, Permux's and [`quigon.config`](../kernel/quigon.config), which comes last.

About the size: the image has to fit its partition, 32 MiB, and lz4 brings it to about 14 MB. You may read that the firmware also limits the uncompressed size to 33 MB. I found no such limit in [depthcharge's source](https://chromium.googlesource.com/chromiumos/platform/depthcharge/+/refs/heads/firmware-skywalker-16378.B/src/arch/arm/boot64.c), but have not tried a bigger kernel.

## Trying a new kernel

The internal disk has two slots: KERN-C (6) is the *stable* one, which the boot menu starts, and KERN-D (15) is the *test* slot. [`quigon-kernel`](../rootfs/overlay/usr/local/bin/quigon-kernel) manages them.

The trick is ChromeOS's own partition attributes. The test slot gets priority 9 and one try, so Ctrl+D picks it, as long as KERN-C has a lower one (0 with the boot menu, 8 without). The firmware uses up the try *before* it starts the kernel, so a kernel that hangs is not started again.

1. Build with a new number, so that the modules of both kernels can be installed side by side, and pack with `ROOTOFF=1`.
2. Copy the modules (`build-7.4-modroot/usr/lib/modules/*`) to `/usr/lib/modules/` on the Chromebook. Keep the old ones.
3. `quigon-kernel try new.kpart`, then shut down or reboot (do not hibernate) and press Ctrl+D on the warning screen.
4. Test. `quigon-kernel` should show the test slot as running. [`check.sh`](../kernel/check.sh) lists the detected hardware, to compare with the old kernel. Sleep once on battery and once on the charger, run [`vaapi/test.sh`](../vaapi/test.sh).
5. Good: `quigon-kernel promote`, from the test kernel. The old kernel moves to the test slot. Test hibernation only now, because a resume starts the stable kernel.
6. Bad: reboot and press nothing. If it hangs, hold the power button first.

If a promoted kernel turns out bad, `quigon-kernel rollback` swaps back. If it does not even start and the boot menu is set up, Ctrl+D into ChromeOS and `cgpt add -i 15 -P 9 -T 1 -S 0 /dev/sda` in its developer shell; the next Ctrl+D starts the old kernel. Without the boot menu, start the USB stick and run the same command there. I have used `try` and `promote` several times, `rollback` not yet.

`quigon-kernel` needs `/swap/swapfile`, because it writes the resume offset into the kernel's command line. See [setting up hibernation](sleep.md#setting-up-hibernation).
