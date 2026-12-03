![carryMEok banner: an anime singer with a purple "ok" pill on her tongue and a "human advisory" label](docs/banner.jpg)

# carryMEok

*by smg108f, lead ELF (Elective Labor Force) of völuntyr*

![carryMEok text logo](docs/logo-text.png)

*What's in the name, fonts and colors: [logo lore](docs/LOGO-LORE.md).*

a vibe coded app/plugin that aids SUNO song makers in redeeming their machine product into a human made effort. it transcribes voice-to-text in subtitle exportable form so it presumably would be useful for covering human-made songs, making lyrical videos, preparing karaoke text for distributor upload and teleprompter pacing just as well.

carryMEok is a macOS app. It listens to a vocal track, works out when each lyric line is sung, lets you check and
fix the timing while the song plays, and exports the lyrics for a teleprompter (made with the **Elgato Prompter** in
mind) or as subtitle and karaoke files. Everything runs **on your Mac**: no audio or lyrics are uploaded anywhere.

## Tutorials

Also in the app, under **Help** (⌘?), and readable offline.

- [Interface Walkthrough](docs/tutorials/interface-walkthrough.md): the quick start, from a song file to timed lyrics.
- [Much Ado About Localization](docs/tutorials/much-ado-about-localization.md): the three engines, languages and second lines.
- [Language Learning with SUNO](docs/tutorials/language-learning-with-suno.md): an essay on learning songcraft and languages with a machine teacher.
- [Human Washing AI](docs/tutorials/human-washing-ai.md): from a SUNO track to singing the whole song yourself.

## Features

1. **Pick a vocals track.** WAV, AIFF, MP3, M4A… An isolated lead vocal works best, but a full mix works too.
   Optionally pick a **backing track** (the instrumental) too, which plays along with the vocals in sync.
2. **Optionally add the lyrics** you already have. They steer the result: you get *your* wording and line breaks,
   timed to the recording. Without lyrics, lines come straight from what was heard.
3. **Pick an engine and transcribe.** See [Engines and languages](#engines-and-languages). With Apple's engine a
   2½-minute song takes a couple of seconds.
4. **Check it while it plays, or sing along.** The current line is shown large with each word lighting up as it's
   sung, the list follows along, and a timeline shows every line as a block over the waveform so misplaced lines
   stand out. Change the speed from 0.5× to 2× in 0.05 steps without changing the pitch (⌥⌘- slower, ⌥⌘= faster, ⌥⌘0 normal), to practise a fast passage or try a slow song at a faster tempo. Change the key of playback up or down
   (⌥⌘[ / ⌥⌘], or the tuning-fork button) to fit your voice. The same panel shows the song's key and the lowest and
   highest notes sung, before and after the change, and the key and scale to set in a live pitch-correction plugin. Loop a
   hard part: ⌘L loops the selected line, right-click > Extend Loop to This Line covers several lines, and shift-drag
   on the timeline (or ⌃⌘A / ⌃⌘B at the playhead) marks any stretch. Mute the vocals (⌥⌘V) to sing over the backing track without the original voice, and mute the
   backing (⌥⌘B) on its own. Muted tracks keep playing silently, so they stay in sync when you unmute them.
5. **Fix what's off.** Edit any line's text, type a new start/end time, or right-click a line to start/end it at the
   playhead, nudge it, split it at the playhead, merge it with the next one, insert or delete lines.
   ⌘T sets the selected line's start to the playhead and moves to the next line, so you can tap along with the song.
   ⌘Z / ⇧⌘Z undo and redo any of these edits.
6. **Optionally add second lines:** a Latin transliteration of Arabic, Japanese, Hebrew… or a translation. See
   [Second lines](#second-lines).
7. **Export.**

| Export | For |
| --- | --- |
| Plain text `.txt`, Rich Text `.rtf`, Word `.docx`, Markdown `.md` | Elgato Prompter scripts (optionally with `[SECTION]` headings, `(m:ss)` start times and second lines) |
| SubRip `.srt`, WebVTT `.vtt` | Subtitles for video editors and players |
| `.lrc` (optionally with per-word times) | Karaoke and music players |
| Advanced SubStation Alpha `.ass` (per-word `\kf` fill) | Karaoke videos and players (Aegisub, VLC, mpv, FFmpeg burn-in) |
| TTML `.ttml` (word-timed, song parts, second lines) | Apple Music and lyric distributors. A check lists likely rejection reasons first |
| Lyric video timeline `.fcpxml` (landscape or vertical) | DaVinci Resolve (File > Import > Timeline) and Final Cut Pro: the song, a title per line, section markers and an empty track for your footage |
| `.carryme` | The project itself (JSON), to come back and keep editing |

Already have timed lyrics from somewhere else? **Import** LRC, SRT, WebVTT or TTML (File > Import Timed Lyrics…,
⇧⌘I, or drop the file on the window) to check and fix them against the audio. Word timings and TTML song parts
come along.

### Second lines

Each line can carry a second line under it, such as the Latin transliteration of a song in a script you don't
read fluently, or a translation.

- **Paste or load it** in the Second lines box. Plain text pairs with the lines verse by verse and row by row.
  A timed file (LRC, SRT, VTT, TTML) pairs by time.
- **Rows don't line up?** Use Pair > By Audio. It romanizes what was heard (on-device) and lines your
  transliteration up with it, so the pairing follows the singing rather than the row order. For Arabic and Hebrew,
  which are mostly written without vowels, it compares consonants, so "habibi" still matches.
- **Fix stragglers** by typing in a row's second line, or right-click > Move Second Lines Down / Up From Here.
- **Right-to-left scripts** (Arabic, Hebrew…) are detected line by line and shown right-aligned and right to left,
  in the editor, while playing and in RTF/Word exports.
- **While playing,** show both lines, the original only, or the second line only (picker in the transport bar,
  or ⌥⌘L to cycle). The second line lights up as the line goes by.
- **Exports** put second lines below each line, use them instead of the original, or leave them out (Export >
  Options). In LRC a second line repeats the timestamp, the usual way players carry translations.

### About the Elgato Prompter

The Prompter scrolls a script; it doesn't play timed subtitles. Elgato's Virtual Prompter (in Elgato Studio)
imports Markdown, text, Word, OpenDocument and HTML files, plus RTF on Mac, and can scroll at a set speed or follow
your voice ("Voice Sync"). carryMEok's prompter exports keep verses as paragraphs and can include each line's start
time, so you can match the scroll speed to the song. Use the `.srt`/`.lrc` exports when you need exact timing.

## Setup

- macOS 26 or later. Developed on macOS 27 with Xcode 27 on Apple silicon.
- An internet connection only for the first use of a language (Apple) or model (Whisper); after that it works
  offline.

### Build and run

```sh
scripts/build-app.sh            # builds build/carryMEok.app
open build/carryMEok.app
```

Or open `Package.swift` in Xcode and run the `CarryMEok` scheme, or `swift run CarryMEok`.

You can also pass files when launching, e.g.
`build/carryMEok.app/Contents/MacOS/CarryMEok vocals.wav lyrics.md --transcribe`, or drop audio, lyrics or a
`.carryme` project onto the window.

### Command-line tool

```sh
swift run carryme "examples/0 Lead Vocals.wav" --lyrics examples/lyrics.md            # print timed lines
swift run carryme "examples/0 Lead Vocals.wav" --lyrics examples/lyrics.md --out out  # write every export format
swift run carryme "examples/0 Lead Vocals.wav" --lyrics examples/lyrics.md --engine whisper --model base
swift run carryme --languages                                                # languages per engine
swift run carryme --key "vocals.wav" --backing "instrumental.wav"            # key and vocal range
```

### Tests

```sh
swift test
```

If the repo lives on a drive that isn't Mac-formatted (exFAT etc.), macOS creates `._*` files that break code
signing of the test bundle. Build somewhere else: `swift test --scratch-path ~/Library/Caches/carryMEok-build`.
`scripts/build-app.sh` already cleans these up for the app.

## Usage tips

- **Stems or the full mix.** carryMEok works with a fully mixed song, but you may get better results from a
  separated lead vocal. Stem separation (in SUNO, in a DAW, or online) is never perfect, since it is trying to
  unmix a finished song, so try both if one comes out rough. Backing vocals on their own usually only cover some
  lines; time the song from the lead vocal or the full mix instead.
- **Sing along.** Load the instrumental as the backing track and mute the vocals (⌥⌘V) to sing over the music
  without the original voice.
- **Give it your lyrics.** Recognition only hears sounds, and sung words are easy to mishear. Homophones, proper
  nouns spelled differently from how they sound, and words respelled to steer how SUNO sings them (like "totes"
  vs. "tots") all come out the way *you* wrote them when you add a lyrics hint. Without one, lines come straight from
  what was heard.
- **Fix the rest by hand.** Right-click a line for timing tools, or select a line and press ⌘T on the beat to set
  its start while the song plays.

### Lyrics hint format

Plain text or Markdown. carryMEok understands:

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

## Engines and languages

All three engines run entirely on your Mac. Pick one in the **Engine** menu; the **Language** menu then lists that
engine's languages. The full list, with an expected-accuracy rating for each, is in
[`docs/localization-support.csv`](docs/localization-support.csv) (as of 2026-12-02; regenerate it with
`swift run carryme --languages-csv`). For planning second lines, it also says whether Google Translate offers
each language (with Google's codes), and lists the 34 languages Google Translate offers that no engine can
transcribe yet, with whether Meta's non-commercial MMS model covers them. Those columns are reference only:
carryMEok never sends anything to Google.

| | Apple (built in) | WhisperKit | Omnilingual ASR |
| --- | --- | --- | --- |
| What it is | macOS's `SpeechAnalyzer` | OpenAI's open Whisper model, run locally by [WhisperKit](https://github.com/argmaxinc/WhisperKit) (MIT) | Meta's open [Omnilingual ASR](https://github.com/facebookresearch/omnilingual-asr) CTC 300M model (Apache 2.0), run with Core ML |
| Languages | 45 language/region variants | about 100 languages, plus auto-detect | about 1,600 languages; it needs no language setting |
| Download | none for languages already on the Mac; macOS fetches others on first use | the model you pick, once, on first use (75 MB to 1.6 GB) | one model, once, on first use (330 MB) |
| Speed (2½-min song, M-series Mac) | ~2 s | ~20–30 s with Base or Small, slower the first time a model loads | ~9 s |
| Lead vocal test | 98% of lyric words lined up | 99–100% (Small), 79–97% (Base), 98% (Large v3 Turbo compressed) | 90%; line starts within 0.15 s of Whisper's (median) |
| Full mix test | 96% | 98% (Small) | 85% |
| Backing vocal test | 27% | 4% (Small) | 22% |

Whisper and Omnilingual models are kept in `~/Library/Application Support/CarryMEok/Whisper`, or a folder you
choose in **Settings** (⌘,), which also lists each downloaded model with its size and a Delete button.

Whisper model sizes: Tiny (75 MB), Base (145 MB), Small (480 MB, the default), Large v3 Turbo compressed (630 MB),
Large v3 Turbo (1.6 GB). The model files come from Argmax's
[whisperkit-coreml](https://huggingface.co/argmaxinc/whisperkit-coreml) repository on Hugging Face; only the model is
downloaded, never your audio.

Omnilingual ASR is the engine for languages the others don't cover, from Cebuano and Zulu to Quechua and Tok Pisin.
carryMEok runs its CTC 300M model, the smallest one, using the Core ML conversion
[aufklarer/Omnilingual-ASR-CTC-300M-CoreML-INT8-10s](https://huggingface.co/aufklarer/Omnilingual-ASR-CTC-300M-CoreML-INT8-10s)
(Apache 2.0, 8-bit weights). A CTC model scores every 20 ms of audio, so word times come from the model itself.
It writes lowercase words without punctuation; with your lyrics that doesn't matter, because your wording wins.
The audio is read in windows of up to 10 seconds, cut at the quietest moment so words aren't split. Its accuracy
ratings in the CSV come from Meta's published error rates for its much larger 7B model, so treat them as a
ceiling; singing has only been tested in English. Larger Omnilingual models (1B to 7B) have no Core ML version yet.

Notes from testing on sung vocals: Whisper is decoded over the whole file rather than in voice-detected chunks,
because chunking dropped whole verses as "[MUSIC]". The lyrics are not passed to Whisper as a prompt, because that
made it repeat itself; your lyrics still shape the result through alignment. Whisper results can vary between runs
(it retries hard passages with some randomness); if a stretch comes out wrong, transcribe again or use a larger model.

### Example song

`examples/` has a song to try it with: `0 Lead Vocals.wav`, `1 Backing Vocals.wav`, the full mix
`playing with problems.mp3`, its lyrics in `lyrics.md`, and its songbook page, `playing with problems.md`. Results per engine are in the table above.

## How it works

- `Sources/CarryCore/Transcriber.swift`: runs `SpeechAnalyzer` + `SpeechTranscriber` on the file and keeps every
  word with its audio time range. The lyrics' words are passed as contextual hints.
- `Sources/CarryCore/WhisperEngine.swift`: the WhisperKit engine: model download, transcription with word
  timestamps, and the models folder.
- `Sources/CarryCore/OmnilingualEngine.swift`: the Omnilingual ASR engine: Core ML inference in 10-second
  windows and greedy CTC decoding into timed words.
- `Sources/CarryCore/Aligner.swift`: lines up the heard words with the lyric words (a fuzzy, word-level
  Needleman–Wunsch alignment that also handles "quick sands" vs "quicksands"). Lyric words that line up take the
  heard times; the rest are estimated from their neighbours; sung phrases not in the lyrics become extra lines.
- `Sources/CarryCore/SecondLines.swift`: pairing second lines by rows, by time, or by audio (romanized
  recognized words), and right-to-left detection.
- `Sources/CarryCore/Exporters.swift`, `TTMLExport.swift`: the export formats, the ASS karaoke writer and the distributor check.
- `Sources/CarryMEok`: the SwiftUI app. `Sources/carryme`: the command-line tool.

## License

carryMEok is free software under the [GNU General Public License, version 3](LICENSE) (GPL-3.0).
Copyright © 2026 smg108f, lead ELF (Elective Labor Force) of völuntyr.

You can use, share and change it. If you share a changed version, share its source under the same license.

## Third-party models and libraries

The Swift libraries are built into the app; the models download on first use. All of these licenses can be
combined with the GPL-3.0.

| What | From | License |
| --- | --- | --- |
| WhisperKit (Swift library) | Argmax | MIT |
| Swift Argument Parser (command-line tool only) | Apple | Apache 2.0 |
| Whisper models (Core ML) | OpenAI, converted by Argmax | MIT |
| Omnilingual ASR CTC 300M | Meta (FAIR) | Apache 2.0 |
| Its Core ML conversion | aufklarer on Hugging Face | Apache 2.0 |
| Omnilingual language list and error rates (in the CSV) | Meta's omnilingual-asr repository | Apache 2.0 |
| MMS language list (in the CSV, reference only) | Meta | the model itself is CC-BY-NC 4.0 and is not used |

## Roadmap

Planned and possible features are in [docs/BACKLOG.md](docs/BACKLOG.md). How carryMEok compares with other lyric, karaoke and practice tools is in
[docs/competitive-landscape.md](docs/competitive-landscape.md).

## Why this exists

The longer story, in the author's own words, is in [ORIGINS.md](ORIGINS.md), and what the name, fonts and colors mean is in [the logo lore](docs/LOGO-LORE.md). The short version: no cash grab here,
just a tool that may or may not be helpful. If it helps you, a comment is appreciated, and if you're feeling
generous you can [buy the author a coffee](https://buymeacoffee.com/smg108f).
