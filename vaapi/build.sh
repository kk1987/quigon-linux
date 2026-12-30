#!/bin/bash
# Build the VA-API driver for the MT8189 video decoder and install it as root. Needs meson and base-devel.
# asahi-va-driver 1.3 (libva-v4l2_request before it was renamed) plus zoan37's patch for MM21, the only output format
# of this decoder, and drain-before-destroy, which stops the last frames of a stream from getting lost.
# 2.0 dropped the converter the patch builds on, so stay on 1.3. Rebuild when libva's driver ABI changes.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
sha=97a49864a5e410e79505285bc3d0b46ba3ee7b4dc2171eecf4c4adae471c3dae
curl -fsSL -o "$w/src.tar.gz" https://github.com/AsahiLinux/asahi-va-driver/archive/refs/tags/1.3.tar.gz
echo "$sha  $w/src.tar.gz" | sha256sum -c --quiet
tar xzf "$w/src.tar.gz" -C "$w"
for p in libva-v4l2-request-mtk-mm21 drain-before-destroy; do patch -s -d "$w/asahi-va-driver-1.3" -p1 < "$here/$p.patch"; done
meson setup --buildtype=release "$w/build" "$w/asahi-va-driver-1.3" > /dev/null
meson compile -C "$w/build"
out=${1:-}
if [[ $out ]]; then install -Dm755 "$w"/build/src/v4l2_request_drv_video.so "$out"
else sudo install -Dm755 "$w"/build/src/v4l2_request_drv_video.so /usr/lib/dri/panfrost_drv_video.so; fi
