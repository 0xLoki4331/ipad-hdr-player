# Project memory

Decisions, what is proven, and what comes next. Newest facts win: correct or remove a line that is no longer true.
This file is public, so the privacy rules in `AGENTS.md` apply to it.

## Versions

| Version | State | What it brought |
| --- | --- | --- |
| 1.0 | Was official, tag `v1.0` | Player, library with posters, show pages |
| 1.1 | Never official | Films played from a folder a Windows laptop shares |
| 1.2 | Replaced | Next Episode card, Skip Intro, preview on the time bar, pinch to fill, audio language, Home banner, format logos, new icon |
| **1.2.2** | **Official since 1 January 2027**, tag `v1.2.2` | Next Episode button, early credits, title over the time bar, darker glass, instant middle tap, larger preview |

## Seen working on the iPad

- Dolby Vision Profile 8.1 and HDR10 films, brightness swipe, posters, show pages, cast.
- 1.2.2 as a whole: "it looks good". The user did not say which parts they tried.

## Not confirmed yet

- The Next Episode card at early credits, and the library moving on after leaving during them.
- Playing from the laptop: speed with a large 4K film, and the Windows helper itself. Only checked against Samba.
- Dolby Vision Profile 5 and 7, Atmos, picture-based subtitles, volume swipe.

## Decisions

- **Look:** Infuse is the model for the library. Full-width artwork that fades to black, no hard edges, tab bar at the bottom.
- **Posters** carry only a small 4K or HD tag. Format logos belong on the page of a film or show, and at the start of a film.
- **Title while playing** is plain text over the time bar: episode small, name bold. No card and no poster, which were clutter.
- **Controls** use clear, dark-tinted glass. Regular glass was too bright over a film.
- **Middle tap** pauses without showing the controls. Double taps on the sides skip both ways.
- **Continue Watching** shows the show's artwork with its logo, never a frame from the episode.
- **Icon:** a clear glass play triangle over a bright orange one, with real refraction. Based on a picture the user gave.
- **Credits:** the file's chapters first, then IntroDB. Pressing Next Episode before the mark teaches the app how long the
  credits of that show are; the card then comes early, but without a countdown, so it never cuts off an ending.
- **A page for previewing glass and animations** was built and removed at the user's wish. Do not bring it back unasked.
- **Online services**, all without an account: Cinemeta (titles), TVmaze (IMDb number), IntroDB (IMDb number, season,
  episode). IntroDB publishes no limits or terms that could be found. Tell the user before adding another one.

## Next

1. **1.3, subtitles:** load `.srt` and `.ass` files that sit next to a film; show styled subtitles with their own fonts,
   colours and positions. Today every subtitle gets one plain style.
2. **1.4, library:** Picture in Picture, favourites, Recently Added, deleting a film in the app (always asking first), cast
   photos for films if a free source exists.

Offered and not asked for: a sleep timer. Not planned: Trakt, playlists, anything that needs a paid Apple account.
Problems the user reports come before any of this.
