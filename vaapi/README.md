# VA-API driver

Hardware decoding of H.264 and VP9 (8 bit) for Chrome, mpv and FFmpeg. In Chrome a 1080p60 video takes 0.87 instead of 2.62 CPU cores, with no command line flags.

```sh
sudo pacman -S meson
vaapi/build.sh        # builds, then installs /usr/lib/dri/panfrost_drv_video.so with sudo
vaapi/test.sh         # compares every frame with software decoding, and checks the speed
```

`build.sh <file>` writes the driver to a file instead. It is not a package: pacman does not know it, and it has to be built again when libva's driver ABI changes.

The source is [asahi-va-driver](https://github.com/AsahiLinux/asahi-va-driver) 1.3 with two patches:

- `libva-v4l2-request-mtk-mm21.patch`, by zoan37: this decoder only writes MediaTek's MM21 format, the patch converts it to NV12 on the GPU.
- `drain-before-destroy.patch`: programs such as FFmpeg destroy the decoder's context at the end of a stream while the last two frames are still being fetched, and these were lost. The context now finishes its frames and waits for whoever is still reading.

The user needs access to `/dev/dma_heap/system`, which a udev rule in the overlay gives to whoever is logged in.

If the test shows about 20 fps, the decoder's clock is at 26 MHz, see [docs/sleep.md](../docs/sleep.md#drivers-that-do-not-survive-a-power-loss).
