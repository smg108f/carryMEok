# carryMEok
an app for transcribing lyrics for singing.

CarryMEok is a macOS app that listens to a vocal track, works out when each lyric line is sung,
and exports the lyrics for a teleprompter (made with the **Elgato Prompter** in mind) or as
subtitles/karaoke files. Everything runs **on your Mac** with Apple's on-device speech
recognition. No audio or lyrics are uploaded anywhere.

## What it does

1. **Pick a vocals track.** WAV, AIFF, MP3, M4A… An isolated lead vocal works best, but a full mix works too.
   Optionally pick a **backing track** (the instrumental) too, which plays along with the vocals in sync.
2. **Optionally add the lyrics** you already have. They steer the result: you get *your* wording and line breaks,
   timed to the recording. Without lyrics, lines come straight from what was heard.
3. **Transcribe.** A 2½-minute song takes a couple of seconds.
4. **Check it while it plays, or sing along.** The current line is shown large with each word lighting up as it's
   sung, the list follows along, and a timeline shows every line as a block over the waveform so misplaced lines
   stand out. Mute the vocals (⌥⌘V) to sing over the backing track without the original voice, and mute the
   backing (⌥⌘B) on its own. Muted tracks keep playing silently, so they stay in sync when you unmute them.
5. **Fix what's off.** Edit any line's text, type a new start/end time, or right-click a line to start/end it at the
   playhead, nudge it, split it at the playhead, merge it with the next one, insert or delete lines.
   ⌘T sets the selected line's start to the playhead and moves to the next line, so you can tap along with the song.
6. **Export.**

| Export | For |
| --- | --- |
| Plain text `.txt`, Rich Text `.rtf`, Word `.docx`, Markdown `.md` | Elgato Prompter scripts (optionally with `[SECTION]` headings and `(m:ss)` start times) |
| SubRip `.srt`, WebVTT `.vtt` | Subtitles for video editors and players |
| `.lrc` (optionally with per-word times) | Karaoke and music players |
| `.carryme` | The project itself (JSON), to come back and keep editing |

### About the Elgato Prompter

The Prompter scrolls a script; it doesn't play timed subtitles. Elgato's Virtual Prompter (in Elgato Studio)
imports Markdown, text, Word, OpenDocument and HTML files, plus RTF on Mac, and can scroll at a set speed or follow
your voice ("Voice Sync"). CarryMEok's prompter exports keep verses as paragraphs and can include each line's start
time, so you can match the scroll speed to the song. Use the `.srt`/`.lrc` exports when you need exact timing.

## Lyrics format

Plain text or Markdown. CarryMEok understands:

```markdown
---
title: My Song
media-language: en-US
---
[verse]
first line
second line

third line, new verse
[chorus]
...
```

- The `---` front matter block is optional. `media-language` (or `language`) picks the recognition language when
  the Language menu is on Automatic, and `title` names the exports.
- `[section]` lines and `# Headings` become section markers (shown in prompter scripts, left out of subtitles).
- Blank lines separate verses.

Line flags in the app: ✓ heard, ⚠︎ under half the words heard clearly, **?** not heard in this track (its time is a
guess, common with backing vocals that only sing some lines; you can leave these out of exports), **+** sung but
not in your lyrics (e.g. an extra "rest, rest, rest"). Keep, edit or delete those.

## Requirements

- macOS 26 or later (uses Apple's `SpeechAnalyzer`). Developed on macOS 27 with Xcode 27.
- The Language menu lists every language Apple's on-device recognizer supports on your Mac
  (`swift run carryme --languages` prints the same list).
- The first time you transcribe in a language, macOS may download its speech model (the same one Dictation uses).
  After that it works offline.

## Build and run

```sh
scripts/build-app.sh            # builds build/CarryMEok.app
open build/CarryMEok.app
```

Or open `Package.swift` in Xcode and run the `CarryMEok` scheme, or `swift run CarryMEok`.

You can also pass files when launching, e.g.
`build/CarryMEok.app/Contents/MacOS/CarryMEok vocals.wav lyrics.md --transcribe`, or drop audio, lyrics or a
`.carryme` project onto the window.

### Command-line tool

```sh
swift run carryme "test/0 Lead Vocals.wav" --lyrics test/lyrics.md            # print timed lines
swift run carryme "test/0 Lead Vocals.wav" --lyrics test/lyrics.md --out out  # write every export format
```

### Tests

```sh
swift test
```

If the repo lives on a drive that isn't Mac-formatted (exFAT etc.), macOS creates `._*` files that break code
signing of the test bundle. Build somewhere else: `swift test --scratch-path ~/Library/Caches/carryMEok-build`.
`scripts/build-app.sh` already cleans these up for the app.

## How it works

- `Sources/CarryCore/Transcriber.swift`: runs `SpeechAnalyzer` + `SpeechTranscriber` on the file and keeps every
  word with its audio time range. The lyrics' words are passed as contextual hints.
- `Sources/CarryCore/Aligner.swift`: lines up the heard words with the lyric words (a fuzzy, word-level
  Needleman–Wunsch alignment that also handles "quick sands" vs "quicksands"). Lyric words that line up take the
  heard times; the rest are estimated from their neighbours; sung phrases not in the lyrics become extra lines.
- `Sources/CarryCore/Exporters.swift`: the export formats.
- `Sources/CarryMEok`: the SwiftUI app. `Sources/carryme`: the command-line tool.

## Test files

`test/` has a song to try it with: `0 Lead Vocals.wav`, `1 Backing Vocals.wav`, the full mix
`playing with problems.mp3`, and its lyrics in `lyrics.md`. On the lead vocal, 98% of lyric words are heard and
lined up; on the full mix, 96%.
