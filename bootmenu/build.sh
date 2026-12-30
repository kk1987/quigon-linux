#!/bin/bash
# build.sh: "Arch Linux" for the firmware's alternate bootloader menu: this board's own depthcharge, reduced to loading KERN-C.
# Sources and output in $W. Needs gcc, bison-free coreboot tools, python venv (kconfiglib) and vboot-utils; builds natively on arm64.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); W=${W:-$HOME/code/quigon-kernel/bootmenu}; mkdir -p "$W"; cd "$W"
G=https://chromium.googlesource.com/chromiumos
get() { # dir url commit
  [[ -d $1 ]] && return; local t=$1.tmp; rm -rf "$t"; git init -q "$t"; git -C "$t" fetch -q --depth 1 "$2" "$3"; git -C "$t" checkout -q FETCH_HEAD
  if [[ -f $here/$1.patch ]]; then git -C "$t" apply "$here/$1.patch"; fi
  mv "$t" "$1"
}
# branch firmware-skywalker-16378.B (ec: main), 2026-12-25
get coreboot        $G/third_party/coreboot     efc749a5485c5dd8c2f03151d049f8cc1a066d84 &
get depthcharge     $G/platform/depthcharge     3114de59787ddfc1887c0fc21e50ad48396580a1 &
get vboot_reference $G/platform/vboot_reference 41fa872c3aca6f39c3d4252bbfcb8cdf5814814c &
get ec              $G/platform/ec              f37b6486b581517b3619e7cdec0bfa456f119f86 &
wait
for d in coreboot depthcharge vboot_reference ec; do [[ -d $d ]] || { echo "$d: download failed, run this again"; exit 1; }; done
[[ -d venv ]] || { python3 -m venv venv; venv/bin/pip -q install kconfiglib; }
export PATH=$W/venv/bin:$PATH
# tools: sconfig (board description -> header), cbfstool (from a vboot copy without -Werror)
if [[ ! -f sc/out/static_fw_config.h ]]; then
  mkdir -p sc/out; u=coreboot/util/sconfig
  for f in lex.yy.c sconfig.tab.c sconfig.tab.h; do cp $u/${f}_shipped sc/$f; done; cp $u/main.c $u/sconfig.h sc/
  gcc -w -Isc -I$u -Icoreboot/src/commonlib/bsd/include -Icoreboot/src/commonlib/include -o sc/sconfig sc/lex.yy.c sc/sconfig.tab.c sc/main.c
  (cd coreboot && ../sc/sconfig --mainboard_devtree=src/mainboard/google/skywalker/devicetree.cb --output_c=../sc/out/static.c \
    --output_h=../sc/out/static.h --output_d=../sc/out/static_devices.h --output_f=../sc/out/static_fw_config.h)
fi
if [[ ! -x coreboot/util/cbfstool/cbfstool ]]; then
  [[ -d vboot_host ]] || { cp -a vboot_reference vboot_host; sed -i 's/-Werror\b//g' vboot_host/Makefile; }
  ln -sfn ../../vboot_host coreboot/3rdparty/vboot
  make -s -j"$(nproc)" -C coreboot/util/cbfstool cbfstool HOSTCFLAGS="-O2 -w" > cbfstool.log 2>&1 || { tail -20 cbfstool.log; exit 1; }
fi
LP=$W/coreboot/payloads/libpayload; cp "$here/libpayload.config" "$LP/.config"
M=(make -C "$LP" -j"$(nproc)" VBOOT_SOURCE="$W/vboot_reference" obj="$W/lp-obj" DESTDIR="$W/lp-install" DOTCONFIG="$LP/.config")
"${M[@]}" olddefconfig > libpayload.log 2>&1; "${M[@]}" >> libpayload.log 2>&1 || { tail -30 libpayload.log; exit 1; }
"${M[@]}" install >> libpayload.log 2>&1
cp "$here/depthcharge.config" depthcharge/.config; (cd depthcharge && KCONFIG_CONFIG=.config olddefconfig Kconfig > /dev/null)
make -C depthcharge -j"$(nproc)" obj="$W/dc-obj" LIBPAYLOAD_DIR="$W/lp-install/libpayload" EC_HEADERS="$W/ec/include" \
  COREBOOT_HEADERS="$W/sc/out" depthcharge > depthcharge.log 2>&1 || { grep -E 'error|undefined' depthcharge.log | head -30; exit 1; }
size dc-obj/depthcharge.elf
