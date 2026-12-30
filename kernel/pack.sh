#!/bin/bash
# pack.sh <out.kpart> [extra cmdline, the internal disk needs resume=... for hibernation, quigon-kernel adds it]: Image + DTB as a FIT, signed with the public ChromeOS developer keys, for a
# ChromeOS kernel partition. No initramfs: UFS, USB storage, ext4 and btrfs are built in, and the root is the partition
# after the kernel's (depthcharge replaces %U with the GUID of the partition it booted). ROOTOFF= is how many partitions
# after: 1 on the internal disk (KERN-C 6, ROOT-C 7), 2 on the USB stick (KERN-A 1, ROOT 3).
# FIT layout from the quigon port's mainline-pack.sh.
set -euo pipefail
W=${W:-$HOME/code/quigon-kernel}; B=$W/${O:-build} K=$W/devkeys; out=$(realpath -m "${1:?output}"); extra=${2:-}
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
lz4 -q -9 -f "$B/arch/arm64/boot/Image" "$t/Image.lz4"
cp "$B/arch/arm64/boot/dts/mediatek/mt8189-quigon-kk.dtb" "$t/quigon.dtb"
cat > "$t/image.its" <<ITS
/dts-v1/;
/ {
	description = "quigon $(cat "$B/include/config/kernel.release")";
	#address-cells = <1>;
	images {
		kernel {
			data = /incbin/("Image.lz4");
			type = "kernel_noload"; arch = "arm64"; os = "linux"; compression = "lz4";
			load = <0>; entry = <0>;
		};
		fdt-1 {
			data = /incbin/("quigon.dtb");
			type = "flat_dt"; arch = "arm64"; compression = "none";
		};
	};
	configurations {
		default = "conf-1";
		conf-1 {
			compatible = "google,obiwan-rev3-sku196620", "google,obiwan-sku196620", "google,obiwan";
			kernel = "kernel"; fdt = "fdt-1";
		};
	};
};
ITS
(cd "$t" && dtc -q -I dts -O dtb -o image.fit image.its)
echo "console=ttyS0,115200n8 console=tty0 loglevel=6 panic=10 irqchip.gicv3_pseudo_nmi=1 cpuidle.governor=teo root=PARTUUID=%U/PARTNROFF=${ROOTOFF:?1 internal, 2 stick} rootwait rw systemd.gpt_auto=0 $extra" > "$t/cmdline"
printf fake > "$t/bootloader"     # required by futility, ignored by depthcharge on arm64
futility vbutil_kernel --pack "$out" --keyblock "$K/kernel.keyblock" --signprivate "$K/kernel_data_key.vbprivk" \
  --version 1 --config "$t/cmdline" --bootloader "$t/bootloader" --vmlinuz "$t/image.fit" --arch aarch64
(($(stat -c %s "$out") <= 32 << 20)) || { echo "$out does not fit the 32 MiB kernel slot"; exit 1; }
futility vbutil_kernel --verify "$out" > /dev/null && echo "$out: $(stat -c %s "$out") bytes, signature ok"
