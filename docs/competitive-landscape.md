# Competitive landscape

*As of December 2026. Prices and features change often: check the vendors' own pages before relying on a
single cell.*

carryMEok covers the practice basics, all on your Mac, and leaves the grading out on purpose. What other
tools have that carryMEok doesn't is mostly what it turns down by design: pitch meters, scores, stems and
chords that treat a machine's demo as the reference you should copy.

## Where carryMEok fits

If you're coming from SUNO, most of these tools come from other worlds: karaoke, subtitles, streaming lyrics
and recording studios.

1. **SUNO** generates the song: the lyrics you wrote, sung by a machine voice, plus stems.
2. **carryMEok** times the lyrics to the vocal on your Mac, then lets you practise singing it: mute the
   machine voice, loop, slow down, change key.
3. **A DAW** (Logic, Reaper, GarageBand and the like) records your own takes, comps and mixes.
4. **Release:** distributor lyrics (TTML), a lyric video (FCPXML timeline), subtitles, a teleprompter script.

## The tools

| Tool | What it's for | Code | Platforms | Cost |
| --- | --- | --- | --- | --- |
| **carryMEok** | Times your lyrics to a sung vocal, lets you practise singing over the backing, and exports for teleprompters, distributors, subtitles and video editors. Everything stays on the Mac. | Open source (GPL-3.0) | Mac (macOS 26+, Apple silicon), app and command line | Free; tip jar |
| Moises | Practice app for musicians: splits songs into stems, then slows, loops and transposes them, with chords and lyrics. | Closed | iPhone, Android, web, Mac and Windows; Stems VST plugin (cloud) | Free tier; paid Pro subscription |
| Musixmatch Pro | Artist portal for official lyrics: syncs them in the cloud and delivers them to Spotify and Apple Music, plus lyric videos. | Closed | iPhone, iPad, web | Free app; artist plans about $30 to $219 |
| Karaoke Sync | Hand-timed karaoke lyrics and lyric videos, with recording and a song catalogue. | Closed | iPhone, iPad, Mac (Apple silicon) | Free; Pro $0.99/month or $5.99/year |
| PowerKaraoke AI CD+G Creator | Makes CD+G karaoke files: removes the vocal and times your lyrics with AI. | Closed | Windows | $119 |
| UltraSinger | Turns a song into an UltraStar karaoke-game file with notes, MIDI and a score. | Open source (MIT) | Mac, Windows, Linux; command line (Python) | Free |
| lyrics-transcriber | Pipeline that builds karaoke lyrics and videos, correcting a transcript against reference lyrics. | Open source (MIT) | Mac, Windows, Linux; command line plus web review | Free; its default transcription uses paid cloud services |
| Aegisub | Subtitle editor known for frame-exact and syllable karaoke timing, mostly used for anime fansubs. | Open source | Mac, Windows, Linux | Free |
| LyricsRunner 2 | Lyrics teleprompter inside the DAW for recording and live shows, with karaoke modes. | Closed | Plugin: VST3, AU, CLAP on Mac; VST3, CLAP on Windows; standalone | $79/year or $229 once; 14-day trial |
| VocLyrics | Shows LRC lyrics inside the DAW, following the playhead, with tap-along timing. | Closed | VST3 plugin; KVR's listings disagree on platforms (the developer site was unreachable) | Unclear: KVR shows both paid and free |

Plugin formats: VST3 and CLAP work in most DAWs, AU in Logic and GarageBand on the Mac.

## Who has what

● has it · ◐ partly, or in progress · ○ carryMEok leaves it out on purpose · blank: not found in what was checked

| | **carryMEok** | Moises | Musixmatch Pro | Karaoke Sync | PowerKaraoke | UltraSinger | lyrics-transcriber | Aegisub | LyricsRunner 2 | VocLyrics |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Getting timings** | | | | | | | | | | |
| Audio stays on the device | ● |  |  | ● | ● | ● | ◐ | ● | ● | ● |
| Automatic transcription | ● | ● | ● |  |  | ● | ● |  |  |  |
| Aligns to lyrics you supply | ● |  | ● |  | ● |  | ● |  |  |  |
| Word-level timing | ● | ◐ | ● | ● | ● | ● | ● | ● | ◐ |  |
| Syllable timing | ○ |  |  | ● |  | ● |  | ● |  |  |
| Duets / overlapping singers | ○ |  |  | ● |  |  |  | ● |  |  |
| **Editing** | | | | | | | | | | |
| Undo / redo | ● |  |  | ● | ● |  |  | ● |  |  |
| Waveform timeline | ● | ● |  | ● | ● |  |  | ● |  |  |
| Import existing timed lyrics | ● |  |  | ● | ● | ● |  | ● | ● | ● |
| Shift a section or whole song | ○ |  |  | ● |  |  |  | ● |  | ◐ |
| Second lines: translation or transliteration | ● |  | ● | ● |  |  |  |  |  |  |
| Right-to-left scripts | ● |  |  |  |  |  |  |  |  |  |
| **Practice** | | | | | | | | | | |
| Mute vocal / backing | ● | ● |  |  | ● |  |  |  |  |  |
| Speed change, pitch kept | ● | ● |  | ◐ |  |  |  |  |  |  |
| Change key | ● | ● |  |  |  |  |  |  |  |  |
| Key and vocal-range detection | ● | ◐ |  |  |  |  |  |  |  |  |
| A–B loop | ● | ● |  | ● | ● |  |  |  |  |  |
| Countdown into a verse | ● |  |  |  |  |  | ● |  |  |  |
| Separate stems from a full mix | ○ | ● |  |  | ● | ● |  |  |  |  |
| Pitch guide, note tracking, scoring | ○ |  |  |  |  | ● |  |  |  |  |
| Chord detection | ○ | ● |  |  |  |  |  |  |  |  |
| Record yourself singing | ○ |  |  | ● |  |  |  |  |  |  |
| Runs inside a DAW as a plugin | ○ | ◐ |  |  |  |  |  |  | ● | ● |
| **Output** | | | | | | | | | | |
| Prompter scripts | ● |  |  |  |  |  |  |  | ● | ◐ |
| SRT / VTT / LRC | ● |  |  | ● |  | ◐ | ● | ● |  | ● |
| TTML for Apple Music and distributors | ● |  | ● |  |  |  |  |  |  |  |
| Distributor rejection check | ● |  |  |  |  |  |  |  |  |  |
| ASS karaoke (`\k`) | ● |  |  |  |  |  | ● | ● |  |  |
| Editable lyric-video timeline (FCPXML) | ● |  |  |  |  |  |  |  |  |  |
| Rendered lyric video (MP4) | ○ |  | ● | ● |  |  | ● |  | ● |  |
| CD+G / UltraStar / MIDI | ○ |  |  |  | ● | ● | ● |  |  |  |

DAWs are left out of the grid: carryMEok works beside one. carryMEok's column comes from its README and
[backlog](BACKLOG.md). The other tools come from vendor pages, app listings and READMEs read on 1–3 December
2026; treat single cells as "as far as could be verified".

## Where each one sits

- **Practice apps (Moises).** The closest rival for SUNO makers learning their songs. carryMEok matches its
  loop, speed, key change and key detection without uploading audio. Moises keeps stems and chords, which
  carryMEok leaves to other tools.
- **Distributor lyrics (Musixmatch Pro, RouteNote).** Cloud sync, then delivery to Spotify and Apple Music.
  carryMEok's TTML export, with its rejection check, gives the same file locally; delivery stays with your
  distributor.
- **Karaoke makers (Karaoke Sync, PowerKaraoke).** Karaoke Sync leads on duets, syllables, recording and
  ready-made MP4 video. carryMEok times automatically, which Karaoke Sync doesn't, and matches its undo, loop,
  speed, import and second lines.
- **Open-source pipelines (UltraSinger, lyrics-transcriber).** UltraSinger is built around pitch: notes, MIDI
  and an in-game score. lyrics-transcriber renders ASS, CD+G and MP4 and counts singers in with 3-2-1, as
  carryMEok's countdown dots now do.
- **Subtitle editors (Aegisub, Subtitle Edit).** Still the bar for syllable `\k` timing and shifting.
  carryMEok's ASS export hands word timing to Aegisub for anyone who wants to go further.
- **DAW lyric plugins (LyricsRunner 2, VocLyrics).** Lyrics that follow the DAW playhead while you record.
  LyricsRunner 2 is a full teleprompter with karaoke modes; VocLyrics reads and writes LRC, so carryMEok's
  LRC export feeds it today. Both need timing tapped in or imported. carryMEok plans to follow the DAW over
  MIDI instead of as a plugin (backlog #24), keeping plugin slots free.

## Left out on purpose

carryMEok's aim is to humanize the demo, not let a machine grade the singer. Most of the field treats the
machine's recording as the answer key: copy its notes, match its pitch, earn a score.

- **Pitch guide, note tracking, scoring** (UltraSinger). A pitch meter reminds you a machine is grading your
  singing. Voices detune between notes and emotion shapes the waver; sing it your way, loop a section, try
  it different ways and comp the best.
- **Stem separation and chords** (Moises, PowerKaraoke, UltraSinger). A SUNO song is synthesized whole, so a
  pulled stem is only a guess at one. Use the stems SUNO or a DAW gives you. Chords suit guitar songs, not
  chiptune-trap; both belong in a separate tool.
- **Recording takes** (Karaoke Sync). GarageBand, Audacity and Reaper already record well.
- **Rendered MP4, CD+G, UltraStar, MIDI** (Musixmatch, Karaoke Sync, lyrics-transcriber). The FCPXML
  timeline lets you build the video yourself in Resolve or Final Cut, and nobody burns CD+G discs anymore.
- **Syllables, duets and shifting** (Karaoke Sync, Aegisub). Syllables suit English poorly; duets add a lot
  of interface, and stacking your own voice is DAW craft. A new SUNO version is a new song, so transcribe it
  again rather than shift.
- **A DAW plugin** (LyricsRunner 2, VocLyrics, Moises). Not for now: DAW plugin slots are better spent on
  meters and visual plugins. Following the DAW over MIDI is planned instead.

## Staying local

Everything runs on the Mac. Things other tools do that stay off the table:

- Cloud transcription or alignment (Musixmatch, RouteNote, AudioShake).
- Fetching lyrics from Genius or Musixmatch.
- YouTube or link download (Karaoke Sync, UltraSinger).
- Generated video backgrounds (Musixmatch).

Few tools here combine automatic, lyrics-guided timing with on-device processing, and none found pairs it
with a distributor check, a video-editor timeline and second lines with right-to-left support.

What's planned next is in the [backlog](BACKLOG.md).

## Sources

- [RouteNote: Best AI lyrics sync tools in 2026](https://routenote.com/radar/?p=6343)
- [Musixmatch Pro (App Store)](https://apps.apple.com/us/app/musixmatch-pro/id1588257741)
- [Apple Music: submit lyrics (TTML)](https://itunespartner.apple.com/music/support/5218-submit-lyrics)
- [Karaoke Sync (App Store)](https://apps.apple.com/us/app/karaoke-sync/id6756337627)
- [PowerKaraoke AI Karaoke CD+G Creator](https://www.powerkaraoke.com/src/prod-ai-karaoke-cd-g-creator-tour.php)
- [UltraSinger (GitHub)](https://www.github.com/rakuri255/UltraSinger)
- [lyrics-transcriber (PyPI)](https://pypi.org/project/lyrics-transcriber/)
- [Moises features](https://moises.ai/features) and [Moises Stems VST](https://moises.ai/features/stems-vst-plugin)
- [Aegisub karaoke timing](https://aegisub.org/docs/latest/karaoke_timing_tutorial/)
- [LyricsRunner 2](https://lyricsrunnervst.com/)
- [VocLyrics (KVR)](https://www.kvraudio.com/product/voclyrics-by-studio9-plugins)
- [Kapwing lyric video maker](https://www.kapwing.com/tools/make/lyric-video)
