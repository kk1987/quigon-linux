#!/bin/bash
# pack.sh <stock.bin> <out.bin> <gbb flags>: your own firmware image (read from this very machine, it holds its HWID and VPD)
# with "Arch Linux" in RW_LEGACY and these GBB flags
set -euo pipefail
W=${W:-$HOME/code/quigon-kernel/bootmenu}; T=$W/coreboot/util/cbfstool/cbfstool
S=${1:?stock.bin}; o=${2:?out.bin}; f=${3:?gbb flags}; [[ $(stat -c %s "$S") == 8388608 ]] || { echo "$S is not an 8 MiB image"; exit 1; }
cp "$S" "$o"; chmod u+w "$o"
# number 0 is what the firmware starts by default, the menu lists the others; the parser wants a NUL at the end
printf '0;altfw/linux;Arch Linux;Arch Linux from the internal disk\n1;altfw/linux;Arch Linux;Arch Linux from the internal disk\n\0' > "$W/altfw.list"
$T "$o" remove -r RW_LEGACY -n altfw/list
$T "$o" remove -r RW_LEGACY -n cros_allow_auto_update      # else ChromeOS's firmware updates put the stock area back
$T "$o" add -r RW_LEGACY -n altfw/list -t raw -f "$W/altfw.list"
$T "$o" add-payload -r RW_LEGACY -n altfw/linux -c lzma -f "$W/dc-obj/depthcharge.elf"
$T "$o" print -r RW_LEGACY
futility gbb -s --flags="$f" "$o" > /dev/null; futility gbb -g --flags "$o"
