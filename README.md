# HDR Player

An iPad player for Dolby Vision / HDR10 / HDR10+ / HLG video in MKV, MP4, TS, AVI, WebM and more.
Playback is [AetherEngine](https://github.com/superuser404notfound/AetherEngine) (LGPL-3.0), which
repackages MKV on the fly so Apple's own decoder plays the Dolby Vision. Needs iPadOS 17.4+.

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

The top bar shows the format, e.g. `Dolby Vision P8 · 3840×2160 · hardware`. Subtitle brightness is in
the subtitles menu, with separate levels for HDR and SDR. The subtitle language is remembered. If something
will not play, `player-log.txt` in the app's folder says why.
