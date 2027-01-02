# HDR Player: notes for coding agents

An iPad video player (SwiftUI, iPadOS 26+, iPad only) for Dolby Vision and HDR films in MKV. One person uses it, on an
iPad Pro M5 with a free Apple ID and a Windows laptop. **There is no Mac**: GitHub Actions compiles everything.
What the app does for its user is in `README.md`. What was decided and what is open is in `MEMORY.md`; read both first.

## Rules

- **This repository is public.** Never commit names of the user's films, file paths, screenshots, player logs, network
  addresses, device IDs, e-mail addresses or passwords. Commit as the GitHub no-reply address set in the local git config.
- **No Dolby, HDR10+ or HDR10 logo files in git.** They live in `Logos/`, which is ignored. The code draws a stand-in without them.
- Never ask for the Apple ID, its password or codes, or the Windows password. The user runs `Windows\Share films.cmd`
  themselves; do not change sharing, firewall or accounts on the laptop.
- No controls or icons that do nothing. No purple/teal/orange "AI" gradients. Show a drawing before a large redesign.
- Test clips are MKV.
- The user is not a programmer: answer briefly, in plain words, and say what has not been tested.
- Smallest change that works. Mark a deliberate shortcut with a `ponytail:` comment that names its limit.

## Build and release

There is no local compiler. Push to `main` to compile; put `[skip ci]` in the message when only documents changed.

```bash
git push origin main
gh run list --branch main --limit 1          # about 10 to 16 minutes, plus waiting for a free Mac
gh run view <id> --log-failed                # compile errors
gh run download <id> -n HDRPlayer -D <empty folder>
```

Then, for every build that is handed over:

1. Raise `CFBundleShortVersionString` in `project.yml` **before** pushing.
2. Copy the artifact to `HDRPlayer-<version>.ipa` in the project folder (`*.ipa` is ignored by git).
3. `python Logos/add.py HDRPlayer-<version>.ipa` puts the official logos in. **The artifact never has them.**
4. The user installs it with Sideloadly over the old one. The signature lasts 7 days.

`HDRPlayer.ipa` is the official version. Replace it only when the user says so, keep the old one as
`Old versions/HDRPlayer-<version>.ipa`, and tag the commit `v<version>`.

A new push cancels the build under way. "The job was not acquired by Runner" means GitHub had no free Mac: run
`gh run rerun <id>`.

## Checks

| What | How |
| --- | --- |
| Intro, credits and next-episode order, and the sound line (`Marks.swift`, `Title.swift`, `Sound.swift`) | `Tests/Marks/main.swift`, runs before every build |
| Reading shared folders (`Engine/Sources/Engine/Shares.swift`) | `Tests/Shares/run.sh` against Samba, runs when that file changes |
| Touch test in the simulator | `Tests/UITests.swift`, only when "Build IPA" is started by hand. The user prefers to test on the iPad, so do not wait for it |
| How Apple draws the icon | "Icon preview" workflow, runs when `Sources/AppIcon.icon` changes. Its pictures are Display P3: convert them before judging colours on Windows |

The simulator has no HDR and no hardware decoding. Dolby Vision, HDR brightness and volume can only be judged on the iPad.
Without a Mac, `player-log.txt` in the app's folder is the only view into a problem, so log what would explain one (`Log.write`).

## Where things are

| File | What it holds |
| --- | --- |
| `App.swift` | `Player` (open, resume, next episode, remembered languages), `Log`, `PlayMode` |
| `PlayerScreen.swift` | Player layout, time bar and its preview, the two kinds of glass (`Glass.film`, `Glass.panel`) |
| `Levels.swift` | `TouchSurface`: taps, swipes and pinch; brightness and volume |
| `Prompts.swift`, `Marks.swift` | Skip Intro and the Next Episode card; where intro and credits are |
| `Panels.swift` | Settings, audio and subtitles, queue |
| `Subtitles.swift` | Drawing subtitles and their style |
| `Sound.swift` | The "Now hearing" line. How sound is played is set in `App.swift` |
| `Licences/` | Licence texts that ship inside the app |
| `FormatBadge.swift` | Format logo at the start of a film, the 4K/HD tag, the format logo on a page |
| `Library.swift` | Titles, what was watched, file info, Cinemeta, TVmaze, IntroDB, pictures on disk |
| `LibraryView.swift`, `TitlePage.swift` | Home, grids and search; the page of a film or show |
| `Laptop.swift`, `Engine/Sources/Engine/Shares.swift` | Films played from the laptop over SMB |
| `Title.swift` | File name to title, season and episode |
| `Engine/` | Wrapper package, there only to switch on AetherEngine options that XcodeGen cannot |
| `project.yml` | XcodeGen project; the `.xcodeproj` is generated and not in git |

## Easy to get wrong

- `AetherEngine` is pinned to 8.0.0. Look at its source for that version rather than guessing at its API.
- `PlaybackClock` changes ten times a second. Observe it only in small views of their own.
- The engine still has the last film's times while it loads the next. Check its state before trusting `duration`.
- `.ended` is final in the engine: playing again means loading again.
- A position of 0 means finished, and no stored position means never played. Keys use the file name.
- Everything added to `OnlineInfo` must be optional, or what older versions saved can no longer be read.
- A single tap on the film waits for a possible double tap. The middle is a view of its own so that pausing does not.
- White and regular glass glare over HDR. Use `Glass.film` on the picture, `Glass.panel` under text.
- The "End Credits" chapter can come more than a minute after the credits really start. That is what `Marks.early` is for.
- The tab view is told it is in a narrow window (`horizontalSizeClass`), because only then iPadOS puts the bar at the bottom.
