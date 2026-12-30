# Louder, clearer speaker

At 100 % volume the built-in speaker is quiet, because dialogue in films and series is mixed about 27 dB below full scale. The amplifier (RT1019P) has no gain setting, so this is done in software, with a filter graph inside PipeWire's speaker node:

1. High-pass at 110 Hz: frequencies this speaker cannot play no longer use up headroom.
2. EQ: -2 dB at 400 Hz, +4 dB at 3 kHz.
3. A true-peak limiter with 5 ms of look-ahead: +13 dB in, at most -3.25 dBFS out. That ceiling is the maximum ChromeOS sets for this speaker.

Computed for the range the speaker can play, dialogue gets about 12 LU louder with the `tv` preset and 8.5 LU with `mild`. Music and other loud material gains about 5 LU and loses dynamics. These numbers are calculated from the signal. I chose the preset by ear, nothing was measured with a microphone.

```sh
sudo pacman -S lsp-plugins-ladspa jq
install -Dm644 wireplumber.conf.d/60-speaker-dsp.conf ~/.config/wireplumber/wireplumber.conf.d/60-speaker-dsp.conf
sudo install -Dm755 speaker-dsp /usr/local/bin/speaker-dsp
systemctl --user restart wireplumber
speaker-dsp tv        # or mild, night, off; after a restart it is tv again
```

- Keep the volume at or below 100 %. Anything above comes after the limiter and clips.
- Notifications get louder too.
- Headphones, HDMI and DisplayPort are not affected.
- For video calls use `mild` or `off`: the louder speaker may be harder on echo cancellation (not tested).

The values are in `gen.py`, which writes the two configurations and `speaker-dsp`. `filter-chain.conf.d/` has the same graph as a separate process: a crash in the plugin then does not take PipeWire down with it.

To undo it, delete the file in `wireplumber.conf.d` and restart WirePlumber.
