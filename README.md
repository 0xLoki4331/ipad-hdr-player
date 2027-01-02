# HDR Player

An iPad player for Dolby Vision / HDR10 / HDR10+ / HLG video in MKV, MP4, TS, AVI, WebM and more.
Playback is [AetherEngine](https://github.com/superuser404notfound/AetherEngine) (LGPL-3.0), which
repackages MKV on the fly so Apple's own decoder plays the Dolby Vision. Needs iPadOS 26+.
TrueHD Atmos is unpacked by [LibTrueHD](https://github.com/superuser404notfound/LibTrueHD) (MIT and Apache-2.0).
Shared folders are read with [SMBClient](https://github.com/kishikawakatsumi/SMBClient) (MIT, © Kishikawa Katsumi).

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
- The **laptop button**, which plays from a folder a Windows PC shares, without copying (below), or
- Open URL, streaming from a web server on the home network.

## Play from a Windows laptop

1. On the laptop, double-click `Windows\Share films.cmd` and choose the folder. It shares that folder read-only with an
   account made just for the iPad, on your own Wi-Fi only. `Stop sharing films.cmd` undoes it.
2. In the app, tap the laptop button and enter the laptop's IP address and that account.

The films join the library. The app only reads them, over SMB 2.1, and keeps the password in the iPad's Keychain.
The laptop has to be awake while you watch. Every video in every folder the account can open is included.

## Library

- Home opens with what you were watching last, large. **Continue Watching** has the rest: it resumes with one tap, and
  offers the next episode once you finish one.
- A small tag on each poster shows 4K or HD, and the page of a film or show has the HDR format.
- The controls name the film, or the show, season and episode, and have a button for the next episode.
- Files named like `Some.Show.S01E03.mkv` are grouped into shows and seasons; everything else is a movie.
- On a show's page, tap an episode to read about it and tap it again to play.
- Posters, logos, descriptions and episode names come from Cinemeta, the public database behind Stremio. The app sends
  it the titles it finds in your file names and nothing else. The cast of a show comes from
  [TVmaze](https://www.tvmaze.com), which gets the show's IMDb number. Everything found is kept on the iPad for use offline.
- When an episode opens, [IntroDB](https://introdb.app) is asked where its intro and credits are. It gets the show's IMDb
  number, the season and the episode.
- Hold a poster to mark it as watched, or to pick the right film if the wrong one was found.

## Controls

- Swipe up or down on the **right** for brightness, on the **left** for volume.
- Tap the **middle** to pause or play. Tap anywhere else for the controls: back, play and forward in the middle, the time
  bar below, and **Next Episode** at the bottom right.
- On the iPad's speakers, 7.1, Dolby Atmos (Digital Plus and TrueHD) and DTS:X are no longer cut down to 5.1.
- Headphones without Apple's Spatial Audio get a stereo mix, unless **Headphone surround** in Settings is on (off at first).
  The line under the switch says what you are hearing.
- A film in Dolby Vision, HDR10+, HDR10 or HLG shows which one for a few seconds as it starts.
- Pinch out to fill the screen, pinch in to see the whole picture again.
- Hold the time bar to see the film at your finger.
- **Skip Intro** and **Skip Recap** appear when the file's chapters or IntroDB know them. Near the end of an episode the
  next one is offered. It starts by itself, unless you close the card or choose Stop under "When it ends".
- The language of the sound and of the subtitles is remembered for the next film.
- Double-tap the right side to skip ahead, the left side to go back. Keep tapping to skip further.
- **Switches button:** a Playback tab with speed, how far a skip goes and what happens when a film ends, and a
  Subtitles tab with font, size, position, brightness (separate for HDR and SDR) and delay.
- **Speech bubble button:** audio and subtitle tracks, and the format. A Dolby Vision film can be switched to the HDR10
  picture inside it, to compare the two.
- **Stack button, top right:** the other films in the app's folder, chapters, and screenshots.

If something will not play, `player-log.txt` in the app's folder says why.
