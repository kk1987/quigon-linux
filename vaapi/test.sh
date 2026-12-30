#!/bin/bash
# Decode 4 s of 1080p60 H.264 (with a B-pyramid) and VP9 on the hardware and in software, compare every frame's md5,
# then check the speed: 200 to 300 fps is normal, about 20 means the decoder clock is at 26 MHz (see vdec-clock-restore).
# Run as the desktop user after a change of kernel, libva or driver.
set -uo pipefail
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT; rc=0
src=testsrc2=size=1920x1080:rate=60,format=yuv420p
ffmpeg -loglevel error -f lavfi -i $src -t 4 -c:v libx264 -profile:v high -preset veryfast -bf 2 -g 120 "$w/h264.mp4" || exit 1
ffmpeg -loglevel error -f lavfi -i $src -t 4 -c:v libvpx-vp9 -b:v 6M -deadline realtime -cpu-used 8 -g 120 "$w/vp9.webm" || exit 1
for f in "$w/h264.mp4" "$w/vp9.webm"; do
  timeout -s KILL 40 ffmpeg -loglevel error -init_hw_device vaapi=va:/dev/dri/renderD128 -hwaccel vaapi -hwaccel_device va \
    -hwaccel_output_format vaapi -i "$f" -vf hwdownload,format=nv12,format=yuv420p -f framemd5 "$f.hw" 2> "$f.log"
  ffmpeg -loglevel error -i "$f" -pix_fmt yuv420p -f framemd5 "$f.sw"
  n=$(grep -vc '^#' "$f.sw"); same=$(paste -d' ' <(grep -v '^#' "$f.hw" | awk -F, '{print $NF}') <(grep -v '^#' "$f.sw" | awk -F, '{print $NF}') | awk '$1==$2' | wc -l)
  echo "${f##*/}: $same of $n frames identical"
  if [[ $n == 0 || $same != "$n" ]]; then rc=1; head -5 "$f.log"; fi
  t=$(date +%s%N); timeout -s KILL 40 ffmpeg -loglevel quiet -hwaccel vaapi -hwaccel_output_format vaapi -i "$f" -f null -
  fps=$((n * 1000000000 / ($(date +%s%N) - t))); echo "${f##*/}: $fps fps"; ((fps > 120)) || { echo "too slow"; rc=1; }
done
exit $rc
