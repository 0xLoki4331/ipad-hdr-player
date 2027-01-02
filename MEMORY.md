# Project memory

Decisions, what is proven, and what comes next. Newest facts win: correct or remove a line that is no longer true.
This file is public, so the privacy rules in `AGENTS.md` apply to it.

## Versions

| Version | State | What it brought |
| --- | --- | --- |
| **1.0** | **Official since 1 January 2027**, tag `v1.0` | Everything up to now: library with posters and show pages, films from the laptop, Next Episode, Skip Intro, preview on the time bar, pinch to fill, format logos, orange icon |
| 1.0.1 | To be tried on the iPad | The preview picture on the time bar is full size; it was squeezed to a sliver by the height of the bar |
| 1.0.2 | To be tried on the iPad | Player laid out like the Apple TV app; 7.1 and height sound kept; Headphone surround; a "Now hearing" line in Settings |

The user had the numbering start again at 1.0. This version was built as 1.2.2, and commits before it mention 1.1 to 1.2.2.
An earlier 1.0 is tagged `v1.0-old`. The install files of all of these are on the laptop, in `Old versions/`.

## Seen working on the iPad

- Dolby Vision Profile 8.1 and HDR10 films, brightness swipe, posters, show pages, cast.
- 1.0 as a whole: "it looks good". The user did not say which parts they tried.

## Not confirmed yet

- 1.0.1: the size of the preview picture while dragging the time bar.
- 1.0.2: the new player layout, and everything about its sound (listed below). The simulator touch test failed on it
  before its first picture: the short clip reached its end without ever being paused. It has no earlier run to compare
  with, so this does not show that the layout is broken.
  Runs made to photograph the new screen gave no picture either; in the last, GitHub's Mac stopped responding, cause unknown.
- The Next Episode card at early credits, and the library moving on after leaving during them.
- Playing from the laptop: speed with a large 4K film, and the Windows helper itself. Only checked against Samba.
- Dolby Vision Profile 5 and 7, Atmos, picture-based subtitles, volume swipe.

## Decisions

- **Look:** Infuse is the model for the library. Full-width artwork that fades to black, no hard edges, tab bar at the bottom.
- **Posters** carry only a small 4K or HD tag. Format logos belong on the page of a film or show, and at the start of a film.
- **Player layout:** as in the Apple TV app. Back, play and forward are round glass in the middle; the title is plain text
  above the time bar (episode small, name bold) with the sound and settings buttons on its row; Next Episode is at the
  bottom right. No card or poster (clutter), and no Info, Insight or Continue Watching buttons.
- **Controls** use clear, dark-tinted glass. Regular glass was too bright over a film. The user left the choice of look to
  the agent, so the proven one stayed.
- **No glow** from the picture onto the controls: asked about, then dropped.
- **Middle tap** pauses without showing the controls. Double taps on the sides skip both ways.
- **Continue Watching** shows the show's artwork with its logo, never a frame from the episode.
- **Icon:** a clear glass play triangle over a bright orange one, with real refraction. Based on a picture the user gave.
- **Credits:** the file's chapters first, then IntroDB. Pressing Next Episode before the mark teaches the app how long the
  credits of that show are; the card then comes early, but without a countdown, so it never cuts off an ending.
- **A page for previewing glass and animations** was built and removed at the user's wish. Do not bring it back unasked.
- **Online services**, all without an account: Cinemeta (titles), TVmaze (IMDb number), IntroDB (IMDb number, season,
  episode). IntroDB publishes no limits or terms that could be found. Tell the user before adding another one.

## Sound (in 1.0.2)

The user listens on the
iPad's speakers and Sony WH-1000XM5 headphones, nothing else.

- Speakers: `audioBridgeMode = .lossless`, the `TrueHDObjectAudio` and `DTSXObjectAudio` traits, `objectAudioRendering`.
  Before 1.0.2, TrueHD and DTS-HD 7.1 were re-encoded to lossy 5.1 and their heights were lost. Dolby Digital Plus Atmos is
  already passed through untouched.
- Headphones: a "Headphone surround" switch (`AudioShaping(binaural: true)`), only with headphones and surround sound.
  It keeps only the 5.1 part of Dolby Digital Plus Atmos, so the user compares it by ear.
  It starts off, so that Dolby Digital Plus Atmos stays with Apple unless the user asks for the switch.
- The engine never drops a Dolby Digital Plus track for a lossless one (`yieldsToLosslessTrack` in 8.0.0), so `.lossless`
  cannot lose an Atmos track. With object audio on, it does prefer TrueHD Atmos and DTS:X.
- Not tried on the iPad.
- `TrackInfo.isAtmos` means Dolby Digital Plus only. Show and log what is really playing (`activeAudioDecoder`).
- LibTrueHD needs its Apache-2.0 text and `NOTICE` shipped with the app.
- HDMI stays as it is. No receiver is used.
- The audio track list keeps its names as they are: the user does not want them changed. What is really being heard
  goes as a line under the Spatial Audio (or Headphone surround) switch in Settings, also when neither switch shows.
- The Spatial Audio switch only sets `allowedAudioSpatializationFormats`, which changes nothing on the Sony headphones (the
  user hears no difference). Show it only when the route can do it (`isSpatialAudioEnabled` on the output port).

## Next

1. **1.1, subtitles:** load `.srt` and `.ass` files that sit next to a film; show styled subtitles with their own fonts,
   colours and positions. Today every subtitle gets one plain style.
2. **1.2, library:** Picture in Picture, favourites, Recently Added, deleting a film in the app (always asking first), cast
   photos for films if a free source exists.

Offered and not asked for: a sleep timer. Not planned: Trakt, playlists, anything that needs a paid Apple account.
Problems the user reports come before any of this.
