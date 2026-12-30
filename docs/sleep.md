# Sleep and hibernation

Closing the lid suspends (s2idle). On battery the machine hibernates after 4 hours; on the charger it stays suspended.

Measured on battery: about 0.55 to 0.7 % of the charge per hour in s2idle, 0.35 to 0.45 W. Switching off Wi-Fi, USB, the input devices or the video decoder before the sleep did not lower it. The fuel gauge counts whole mAh, so tests shorter than about 40 minutes say nothing; [`sleep-power.py`](../sleep-power/sleep-power.py) does such rounds.

## Setting up hibernation

There is no initramfs, the kernel resumes by itself. It needs a swap file on ROOT-C and its place on the command line.

```sh
sudo btrfs subvolume create /swap
sudo btrfs filesystem mkswapfile --size 8g /swap/swapfile
echo '/swap/swapfile none swap defaults,pri=0 0 0' | sudo tee -a /etc/fstab
sudo swapon -p 0 /swap/swapfile
```

It has to be in use all the time, systemd wants that; priority 0 puts it behind zram. `quigon-kernel` writes `resume=` and `resume_offset=` into any kernel it installs, so the simplest way to get them is `quigon-kernel try stable`, Ctrl+D at the next start, then `quigon-kernel promote` and another reboot. If you make the file again, its offset changes and the kernel has to be installed again too.

For KDE set "Standby, then hibernate" in the power settings (`SleepMode=3` in `~/.config/powerdevilrc`), then `systemctl --user restart plasma-powerdevil`. PowerDevil checks once, when it starts, whether hibernation is possible.

The rest is in the overlay: [`hibernate.conf`](../rootfs/overlay/etc/systemd/sleep.conf.d/hibernate.conf) and the sleep hooks. Test with `hibernate/hibernate.sh <log> reboot`, started through `systemd-run` as root because the network goes away. It writes the image, resets, and should come back by itself.

Two warnings. Do not mount ROOT-C from a USB stick while the machine hibernates, it would damage the filesystem; ChromeOS does not touch it. And a different kernel cannot read the image: the machine then starts normally, and what was not saved is lost.

## Drivers that do not survive a power loss

[`hibernate-detach`](../rootfs/overlay/usr/local/libexec/quigon/hibernate-detach) takes these off the hardware before a hibernation and puts them back after it:

- `pcie_mediatek_gen3` skips its initialisation on resume, because the default sleep state is s2idle. It is only unbound. Unloading the module leaks an interrupt mapping and the next CPU offline crashes the kernel.
- `xhci-mtk` never initialises the controllers again. A USB stick looks as if it had been pulled out, so unmount it before you hibernate.
- `mtk_scp` does not load its firmware again, and the video decoder depends on it. A program that has the decoder open keeps the module loaded, so the script **kills** it. Chrome restarts its GPU process by itself; a player that is decoding on the hardware ends. This has been through one real hibernation, with Chrome holding the decoder.

The clock of the decoder also falls back to 26 MHz while the kernel believes it runs at 624 MHz. 1080p then plays at 23 fps. [`vdec-clock-restore`](../rootfs/overlay/usr/local/libexec/quigon/vdec-clock-restore) sets it again through `/dev/mem`. The proper place would be the kernel's clock driver.

## Video decoding hung after a sleep

**Symptom**: the first hardware decode after a sleep usually timed out. (After about every third sleep in a row it worked.)

**Cause**: in system sleep the kernel powers off the decoder's domain, VDE0, and the encoder's, VEN0. It first closes their bus protection and waits up to a second for the hardware to acknowledge. The acknowledgement needs the clock of the SMI common (`mminfra_smi`), and the display, which goes to sleep earlier, had been the last to hold it. The power-off failed half way and `scpsys_power_off_internal()` returned without opening the protection again. The kernel considered the domain on, but the decoder could not reach the memory.

With the machine awake and the screen off, there was no acknowledgement in 3 seconds. With only that clock switched on by hand it took 2 to 5 µs. [`bus-ack.py`](../hibernate/bus-ack.py) shows this.

**Fix**: [the device tree](../kernel/dts/mt8189-quigon-kk.dts) gives both domains that clock as a *subsys* clock (a name with a `-`), which the driver holds until the protection is set. Three sleeps in a row powered both domains off, and the last phase of suspending went from 2040 to 36 ms. Proposed to zoan37 as [PR #1](https://github.com/zoan37/lenovo-slim3-chromebook-omarchy/pull/1).

[`vdec-bus-unblock`](../rootfs/overlay/usr/local/libexec/quigon/vdec-bus-unblock) is the older workaround, for kernels without the fix. It does nothing when the protection is open.

The encoder has not been tested, its driver is not loaded here.

## Long sleeps on the charger hung

**Symptom**: with the charger in, the machine did not wake from sleeps longer than about 8 minutes, 7 times out of 7. On battery it always did. Six times the hard lockup detector rebooted it after about 10 minutes; the seventh time, with the detector off, it stayed hung.

**Probable cause**: the USB controller `11200000` (USB-C port 0) does not go to sleep with the charger in, which probably keeps its wake signal to the SoC's power manager on. The SoC woke every 2 ms, with no interrupt the kernel would have seen, and went back to sleep. Somewhere in there it most likely hung. I have not found where, nor why the charger keeps the controller awake.

**Fix**: the device tree takes the wake-up function from this controller. A device on that port can no longer wake the machine. So far a 15 minute sleep on the charger has worked once with the fix, and once with the controller unbound.

[`spm-wake.py`](../sleep-power/spm-wake.py) prints what woke the SoC. [`hang-trap.sh`](../sleep-power/hang-trap.sh) is meant to make the embedded controller reset the machine when it hangs while waking up, which should keep the kernel log. It has not caught a hang yet.

## Other settings in the overlay

- PCIe L1.2 is on while awake and off in sleep, where it hangs the SoC (zoan37). TLP must not touch ASPM, see [`10-quigon.conf`](../rootfs/overlay/etc/tlp.d/10-quigon.conf).
- The hard lockup detector is off. In s2idle it takes sleeping CPUs for locked up ones.
