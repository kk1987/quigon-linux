#!/bin/bash
# patch.sh [base]: put the MT8189 patches on a kernel, one commit each; stops at the first failure.
#   base next-20261008 (default): tree linux-next/, branch "quigon"
#   base v7.4: tree linux-7.4/ (a worktree of linux-next/, made here), branch "quigon-7.4"; fetch the tag first
#   + patchwork series 1158200 (MT8189 clocks v6) and 1172898 (Genio 520/720 EVK v3, brings mt8189.dtsi)
#   + quigon device trees and patches (zoan37/lenovo-slim3-chromebook-omarchy), in Permux's order (quigon.series)
#   + the SoC-level fixes of Permux (0007 is only for Rust, which we do not build)
# W=<dir> with linux-next/, quigon-port/, permux/ and series-<id>.mbox (default ~/code/quigon-kernel)
set -euo pipefail
W=${W:-$HOME/code/quigon-kernel}; P=$W/quigon-port/port/quigon; X=$W/permux/kernel/patches; base=${1:-next-20261008}
declare -A only=()      # patch -> git apply options for this base, "skip" when the base has it all
case $base in
next-20261008) tree=$W/linux-next branch=quigon ;;
v7.4) tree=$W/linux-7.4 branch=quigon-7.4
  [[ -d $tree ]] || git -C "$W/linux-next" worktree add -q --detach "$tree" $base
  # fixed upstream in 7.4
  only[mainline-mtk-crtc-route-priv.patch]=skip only[mainline-mm-vma-mmap-error-unlink.patch]=skip only[0002-mtk-wdt-stop-in-sleep.patch]=skip
  only[mainline-mt8189-dp-review-fixes.patch]=--exclude=drivers/gpu/drm/mediatek/mtk_crtc.c
  only[mainline-mt8189-display.patch]=--3way
  # its clock code does nothing with MT8189's pm_features = 0, only the match data counts
  only[mainline-panfrost-mt8189-suspend.patch]=--include=drivers/gpu/drm/panfrost/panfrost_drv.c ;;
*) echo "no patch list for $base"; exit 1 ;;
esac
cd "$tree"
git am --abort 2>/dev/null || true
[[ -z $(git status --porcelain --untracked-files=no) ]] || { echo "$tree has uncommitted changes"; exit 1; }
git checkout -q -B $branch $base
for id in 1158200 1172898; do git am -q --3way "$W/series-$id.mbox"; echo "ok series $id"; done
cp "$P"/mainline/*.dts "$P"/mainline/*.dtsi "$P"/mainline/mt8189-pinfunc.h arch/arm64/boot/dts/mediatek/
git add arch/arm64/boot/dts/mediatek; git commit -qm 'quigon device trees'
ap() { local o=${only[$(basename "$1")]:-}; [[ $o != skip ]] || { echo "skip $(basename "$1")"; return; }
  git apply --index --whitespace=nowarn $o --exclude='arch/arm64/boot/dts/mediatek/mt8189-quigon*' "$1" || { echo "FAILED $1"; exit 1; }
  git commit -q --allow-empty -m "$(basename "$1")"; echo "ok $(basename "$1")"; }
while read -r p; do [[ -z $p || $p == \#* ]] || ap "$P/patches/$p"; done < "$X/quigon.series"
for p in "$X"/000[1234568]-*.patch; do ap "$p"; done
