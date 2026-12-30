# quigon-linux

Arch Linux ARM with KDE Plasma on the Lenovo Chromebook m 14" (14M8911), next to ChromeOS. MediaTek Kompanio 540 (MT8189), ChromeOS board `skywalker`, variant `quigon`.

This is what I run on my own machine every day, not a distribution. The hard part, making the hardware work on a mainline kernel, was done by [zoan37](https://github.com/zoan37/lenovo-slim3-chromebook-omarchy), with further fixes from [Permux](https://github.com/permuxlinux/permux). If you want a finished port, look at theirs first. This repository has what I added on top:

- A **boot menu entry** for Linux in the firmware's own developer screen. Linux is the default, Ctrl+D is ChromeOS, and ChromeOS cannot push it aside. → [docs/boot-menu.md](docs/boot-menu.md)
- **Two kernel slots**: a new kernel gets one try, and a hang costs one reboot. → [docs/kernel.md](docs/kernel.md)
- **Hibernation**, and sleep that turns into hibernation after 4 hours on battery. → [docs/sleep.md](docs/sleep.md)
- **Two sleep bugs fixed in the device tree**: video decoding hung after most sleeps, and long sleeps on the charger ended in a hang. → [docs/sleep.md](docs/sleep.md)
- The FocalTech touchpad some of these boards have, an Fn lock, a stepped keyboard backlight key.
- A fix for the VA-API driver, which lost the last two frames of a stream. → [vaapi/](vaapi/README.md)
- A louder, clearer built-in speaker, with PipeWire only. → [audio/](audio/README.md)

## Will it work on my machine?

Everything here was tested on one machine: board `quigon` rev3, SKU `0x3000c`, 8 GB of RAM, 128 GB UFS, FocalTech touchpad, MT7922 Wi-Fi. zoan37's IdeaPad Slim 3 Chromebook is the same board with an Elan touchpad; for that one, leave the whole `&i2c7` block out of [the device tree](kernel/dts/mt8189-quigon-kk.dts). Other MT8189 Chromebooks need another device tree.

What works: display, GPU (Panfrost), touchpad, touchscreen, keyboard, Wi-Fi, Bluetooth, speakers, microphone, camera, HDMI, sleep, hibernation, H.264 and VP9 decoding. HEVC decoding does not: the kernel driver lacks it for this decoder.

## Before you start

- **You can lose data and you can brick the machine.** Developer mode wipes ChromeOS's user data, and so does `install-internal.sh`. Writing the firmware needs a SuzyQ debug cable, which is also what repairs a bad write.
- The internal disk is not encrypted in this setup.
- The new user is locked until you set a password (step 3) and can use `sudo` without one. `sshd` is on, and your ssh key opens root as well. Change this to your taste in [`mkrootfs.sh`](rootfs/mkrootfs.sh).
- You need a second arm64 machine with Arch Linux ARM to build on. I have not tried cross-building.

## Installing

1. Turn on developer mode. For the boot menu and the serial console also open CCD, while the machine is still empty: opening it wipes the user data again. [docs/boot-menu.md](docs/boot-menu.md) has the steps.
2. Build the kernel, on the build machine ([docs/kernel.md](docs/kernel.md) explains the pieces):

   ```sh
   kernel/fetch.sh
   kernel/patch.sh v7.4
   S=linux-7.4 O=build-7.4 kernel/build.sh 5
   O=build-7.4 ROOTOFF=2 kernel/pack.sh ~/code/quigon-kernel/usb.kpart        # for the USB stick
   O=build-7.4 ROOTOFF=1 kernel/pack.sh ~/code/quigon-kernel/internal.kpart   # for the internal disk
   ```

3. Build the system and write it to a USB stick (8 GB or more, erased):

   ```sh
   sudo NEWUSER=me TIMEZONE=Europe/Berlin rootfs/mkrootfs.sh ~/code/quigon-kernel/rootfs ~/.ssh/id_ed25519.pub
   sudo arch-chroot ~/code/quigon-kernel/rootfs passwd me      # nobody can log in without this
   sudo O=build-7.4 rootfs/mkusb.sh image
   sudo O=build-7.4 rootfs/mkusb.sh /dev/sdX
   ```

   Some packages that Arch Linux ARM lacks come from Omarchy's repository. Before the first of these commands, the build machine needs the tools and that repository's key:

   ```sh
   sudo pacman -S arch-install-scripts btrfs-progs vboot-utils rsync
   sudo pacman-key --keyserver hkps://keys.openpgp.org --recv-keys 40DFB630FF42BCFFB047046CF0134EE680CAC571
   sudo pacman-key --lsign-key 40DFB630FF42BCFFB047046CF0134EE680CAC571
   ```

   The package list is [`rootfs/packages.txt`](rootfs/packages.txt); it is mine, edit it.

4. On the Chromebook allow booting from USB (`crossystem dev_boot_usb=1` in ChromeOS's shell, or GBB flag `0x10`), start the stick with Ctrl+U, and check that the hardware works.
5. Copy `internal.kpart` and [`rootfs/install-internal.sh`](rootfs/install-internal.sh) to the stick's `/root` and run it from there as root. It shrinks ChromeOS's STATE partition to 24 GiB, **which erases your ChromeOS data**, and refuses to run unless the partitions are where the 128 GB model has them.

   Linux then has one try: Ctrl+D on the warning screen starts it, and if it does not come up, the next Ctrl+D is ChromeOS. Once it runs, keep it: `sudo cgpt add -i 6 -P 8 -T 0 -S 1 /dev/sda` (8, because the test slot of `quigon-kernel` uses 9). With the boot menu set up, use `-P 0` instead, so that Ctrl+D is ChromeOS again.

6. Set up the [boot menu](docs/boot-menu.md), the [swap file for hibernation](docs/sleep.md#setting-up-hibernation) and the [video driver](vaapi/README.md).

I installed my machine with these scripts on 2026-12-25 and have changed them since: the user name, the partition check and the second kernel slot are newer. Fetching, patching and configuring the kernel were run again from nothing for this repository, with the same result as the kernel I run. **The installer in its current form has not been run**, so read it before you use it.

ChromeOS still works after the installation: Ctrl+D starts it, and it made itself a new data partition. I have not seen yet whether one of its firmware updates leaves the boot menu alone, as it should. Keep the USB stick and a [ChromeOS recovery stick](https://support.google.com/chromebook/answer/1080595) at hand.

## What is where

| Directory | Contents |
|---|---|
| [`kernel/`](kernel/) | fetch, patch, configure, build and sign the kernel; the device tree; `check.sh` lists what a kernel detected, to compare two of them |
| [`bootmenu/`](bootmenu/) | the alternate bootloader: patches for depthcharge, libpayload and vboot, and the build |
| [`rootfs/`](rootfs/) | system image, USB stick, installer. `rootfs/overlay/` is copied over the root filesystem |
| [`hibernate/`](hibernate/) | test scripts for hibernation and for the decoder after sleep |
| [`sleep-power/`](sleep-power/) | what draws power in sleep, what woke the SoC, and a trap for hangs in sleep |
| [`vaapi/`](vaapi/) | the VA-API driver: two patches, build and test |
| [`audio/`](audio/) | speaker processing for PipeWire |
| [`scripts/suzyq.sh`](scripts/suzyq.sh) | the serial consoles behind a SuzyQ cable, by zoan37 |

### In the overlay

`rootfs/overlay/` mirrors the root filesystem. Worth knowing about:

| File | What it does |
|---|---|
| [`/usr/local/bin/quigon-kernel`](rootfs/overlay/usr/local/bin/quigon-kernel) | manages the two kernel slots: `status`, `try`, `cancel`, `promote`, `rollback`. See [docs/kernel.md](docs/kernel.md#trying-a-new-kernel) |
| [`/etc/keyd/default.conf`](rootfs/overlay/etc/keyd/default.conf) | F1 to F12 on the top row with Fn, Alt or Ctrl; Fn+Esc toggles an Fn lock |
| [`/usr/local/bin/quigon-kbd-light`](rootfs/overlay/usr/local/bin/quigon-kbd-light) | the keyboard backlight key steps through off, 100, 50 and 20 %. keyd runs it |
| [`/usr/local/libexec/quigon/fnlock-osd`](rootfs/overlay/usr/local/libexec/quigon/fnlock-osd) | shows the Fn lock's state on the screen in Plasma |
| [`/etc/udev/rules.d/90-quigon-keyboard.rules`](rootfs/overlay/etc/udev/rules.d/90-quigon-keyboard.rules) | makes the Quick Insert key Caps Lock |
| [`/etc/libinput/local-overrides.quirks`](rootfs/overlay/etc/libinput/local-overrides.quirks) | pressure threshold for the FocalTech touchpad: the cursor no longer moves before a two-finger scroll |
| [`/usr/local/libexec/quigon/hibernate-detach`](rootfs/overlay/usr/local/libexec/quigon/hibernate-detach) | takes drivers that do not survive a power loss off the hardware around a hibernation. A sleep hook runs it. See [docs/sleep.md](docs/sleep.md#drivers-that-do-not-survive-a-power-loss) |
| [`/usr/lib/systemd/system-sleep/quigon-battery-log`](rootfs/overlay/usr/lib/systemd/system-sleep/quigon-battery-log) | logs the charge before and after each sleep: `journalctl -t quigon-sleep` |
| [`/etc/udev/rules.d/70-quigon-gpu-devfreq.rules`](rootfs/overlay/etc/udev/rules.d/70-quigon-gpu-devfreq.rules) | a higher minimum GPU clock for smoother scrolling, by zoan37 |

## Licences

My own files are under the [MIT licence](LICENSE), except the patches, which follow the project they patch. Files by others keep their licence. The texts are in [`LICENSES/`](LICENSES/).

| Files | Licence | From |
|---|---|---|
| `kernel/dts/mt8189-quigon-kk.dts` | GPL-2.0 or MIT | mine, the touchpad node is from ChromeOS's kernel, Copyright (C) 2025 Google Inc. |
| `bootmenu/depthcharge.patch`, `bootmenu/depthcharge.config` | GPL-2.0 or later | for [depthcharge](https://chromium.googlesource.com/chromiumos/platform/depthcharge) |
| `bootmenu/coreboot.patch`, `bootmenu/libpayload.config` | BSD-3-Clause (libpayload) | for [coreboot's libpayload](https://chromium.googlesource.com/chromiumos/third_party/coreboot) |
| `bootmenu/vboot_reference.patch` | BSD-3-Clause (vboot_reference) | for [vboot_reference](https://chromium.googlesource.com/chromiumos/platform/vboot_reference) |
| `rootfs/overlay/usr/local/share/quigon/devkeys/*` | BSD-3-Clause (vboot_reference) | ChromeOS's public developer keys, copied from vboot_reference. They are not secret |
| `vaapi/drain-before-destroy.patch` | GPL-3.0 or later | for [asahi-va-driver](https://github.com/AsahiLinux/asahi-va-driver) |
| `vaapi/libva-v4l2-request-mtk-mm21.patch` | GPL-3.0 or later | by zoan37, unchanged, for the same driver |
| `scripts/suzyq.sh`; in `rootfs/overlay/`: `etc/modprobe.d/quigon-mainline-audio.conf`, `etc/udev/rules.d/70-quigon-{dma-heap,gpu-devfreq,pcie-l1ss}.rules`, `etc/systemd/system/quigon-ec-suspend-timeout.service`, `usr/lib/systemd/system-sleep/quigon-pcie-l1ss`, `usr/local/libexec/quigon/pcie-l1ss` | MIT (zoan37) | [zoan37](https://github.com/zoan37/lenovo-slim3-chromebook-omarchy), unchanged or nearly so. The layout of the kernel image in `kernel/pack.sh` is also theirs |
| `rootfs/overlay/usr/share/alsa/ucm2/**` | MIT (zoan37), BSD-3-Clause (ChromiumOS, the text in `BSD-3-Clause-vboot_reference.txt`) | by zoan37, unchanged, converted from ChromeOS's sound profile for this board |
| `rootfs/overlay/etc/keyd/default.conf`, `rootfs/overlay/etc/libinput/local-overrides.quirks` | MIT (Permux) | the F1 to F12 mapping and the first quirk are from [Permux](https://github.com/permuxlinux/permux), the rest is mine |

The kernel patches are not in this repository. `kernel/fetch.sh` downloads them from zoan37, Permux and the kernel's patchwork; they are GPL-2.0 like the kernel.

Much of this was written with Claude Code.
