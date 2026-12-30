#!/bin/bash
# fetch.sh: get what patch.sh, build.sh and pack.sh work on into $W (default ~/code/quigon-kernel), at the revisions the
# tested kernel (kk5, Linux 7.4) was built from. About 1 GB to download; run it again to continue after a failure.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); W=${W:-$HOME/code/quigon-kernel}; mkdir -p "$W/devkeys"
K=https://git.kernel.org/pub/scm/linux/kernel/git
get() { [[ -d $W/$1/.git ]] || git init -q "$W/$1"; git -C "$W/$1" fetch -q --depth 1 "$2" "$3"; } # dir url what
repo() { get "$@"; git -C "$W/$1" checkout -q --detach FETCH_HEAD; echo "ok $1"; }
repo quigon-port https://github.com/zoan37/lenovo-slim3-chromebook-omarchy.git 27ba99f3475e14cd7e5cff7388cdcbc0aea41ac2
repo permux https://github.com/permuxlinux/permux.git e4b7c8477a56dff6677dfd09822348fead3ea6bc
while read -r id sum; do
  f=$W/series-$id.mbox
  [[ -s $f ]] || { curl -fsSL -o "$f.part" "https://patchwork.kernel.org/series/$id/mbox/"; mv "$f.part" "$f"; }
  # the sum covers the diffs only: patchwork adds later Reviewed-by lines to the mails
  [[ $(git patch-id --stable < "$f" | cut -c1-40 | sha256sum | cut -d' ' -f1) == "$sum" ]] ||
    { echo "series $id is not the one tested: delete $f and run this again"; exit 1; }
  echo "ok series $id"
done <<'S'
1158200 b4d37acc40c98b605dff8222370d21472775abb5d771ad9519ac34985b99f612
1172898 a746781b8dcd6805c8cde08e0ac5e96e8e0aad9fdc20f16e0e348dff2ea4bb63
S
cp "$here"/../rootfs/overlay/usr/local/share/quigon/devkeys/* "$W/devkeys/"
# linux-next too, for 7.4 as well: one patch is merged three-way and needs the files it was made for
for t in next/linux-next.git:next-20261008 torvalds/linux.git:v7.4; do
  git -C "$W/linux-next" rev-parse -q --verify "refs/tags/${t#*:}" > /dev/null 2>&1 || get linux-next "$K/${t%:*}" "refs/tags/${t#*:}:refs/tags/${t#*:}"
  echo "ok ${t#*:}"
done
