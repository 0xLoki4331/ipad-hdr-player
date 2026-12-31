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

- Swipe up or down on the **right** for brightness, on the **left** for volume.
- Tap the **middle** to pause or play. Tap anywhere else for the controls.
- A film in Dolby Vision, HDR10+, HDR10 or HLG shows which one for a few seconds as it starts.
- Double-tap the right side to skip ahead, the left side to go back. Keep tapping to skip further.
- **Switches button:** speed, what happens when a film ends, how far a skip goes, and the subtitles' size,
  position, font, brightness (separate for HDR and SDR) and delay.
- **List button:** audio and subtitle tracks, and the format. A Dolby Vision film can be switched to the HDR10
  picture inside it, to compare the two.
- **Wand button, above the list of films:** the logo, buttons and panels over a still from one of your films, with
  sliders and every animation to choose from. The player uses what you choose.
- **Stack button, top right:** the other films in the app's folder, chapters, and screenshots.

If something will not play, `player-log.txt` in the app's folder says why.
