# HDR Player

An iPad player for Dolby Vision / HDR10 / HDR10+ / HLG video in MKV, MP4, TS, AVI, WebM and more.
Playback is [AetherEngine](https://github.com/superuser404notfound/AetherEngine) (LGPL-3.0), which
repackages MKV on the fly so Apple's own decoder plays the Dolby Vision. Needs iPadOS 26+.

GitHub Actions builds it, so no Mac is involved. Every push to `main` produces an unsigned `HDRPlayer.ipa`.

## Install from Windows with a free Apple ID

1. Install iTunes and iCloud from the links on <https://sideloadly.io> (Apple's web versions; the
   Microsoft Store versions do not work), then Sideloadly itself.
2. Download the `HDRPlayer` artifact from the latest run in the Actions tab and unzip it once to get `HDRPlayer.ipa`.
3. Plug in the iPad, tap **Trust**, drop the IPA on Sideloadly, enter your Apple ID, press **Start**.
4. On the iPad: Settings › Privacy & Security › **Developer Mode** on (restarts), then
   Settings › General › VPN & Device Management › your Apple ID › **Trust**.

A free Apple ID signature lasts 7 days. Leave Sideloadly's auto-refresh on, or repeat step 3.
Reinstalling over the top with the same Apple ID keeps your videos; deleting the app deletes them.

## Add videos

- iTunes › iPad › File Sharing › HDR Player, or
- Files app: On My iPad › HDR Player, or Open File to play from a USB drive without copying, or
- Open URL, streaming from the PC over Wi-Fi.

## Controls

- Swipe up or down on the **right** for brightness, on the **left** for volume. The bars at the top are sliders too.
- Double-tap the right side to skip 10 seconds ahead, the left side to go back. Keep tapping to skip further.
- Subtitle size, font, position and brightness (separate for HDR and SDR) are under the text-size button.
- The half-filled circle switches a Dolby Vision film to its HDR10 picture, to compare the two.

The line under the title shows the format, e.g. `Dolby Vision P8 · 3840×2160`. The subtitle language is
remembered. If something will not play, `player-log.txt` in the app's folder says why.
