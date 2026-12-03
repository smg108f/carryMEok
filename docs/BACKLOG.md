# carryMEok feature backlog

Ideas from a review of similar lyric-timing, karaoke and teleprompter tools, with a rough size
(S = an afternoon, M = a few days, L = a week or more) and where each stands. Last updated 2026-12-02.

| # | Feature | Size | Status |
| --- | --- | --- | --- |
| 1 | Undo / redo | S | Done |
| 2 | A–B loop | S | Done |
| 3 | Key change, key detection and finer speed steps | S | Done |
| 4 | Import LRC / SRT / VTT / TTML | S–M | Done |
| 5 | TTML export with an Apple-style lint | S–M | Done |
| 6 | On-device stem separation | L | Out of scope (possible separate app) |
| 7 | Pitch guide from the lead vocal, plus UltraStar and MIDI export | M–L | Low priority, ignore |
| 8 | Record a take over the backing track | M | Low priority, ignore (standalone app) |
| 9 | Lyric video timeline for DaVinci Resolve / Final Cut (FCPXML) | M | Done |
| 10 | ASS karaoke (`\k`) export | S | Done |
| 11 | Full-screen sing-along on a second display, with teleprompter mirror flip | S–M | Low priority |
| 12 | Duets and overlapping lines | M | Low priority |
| 13 | Shift a section or the whole song | S | Low priority, ignore |
| 14 | Second lines (transliteration or translation) and syllable timing | M | Second lines: Done. Syllables: low priority, ignore for now |
| 15 | Improve A–B loop UI/UX | S–M | Low priority |
| 16 | Track the vocal's musical notes (a reference for a pitch meter) | M | Low priority, ignore |
| 17 | Chord detection | M | Low priority, ignore (belongs in a stem separator) |
| 18 | DAW plugin version of carryMEok | L | Assess later, after the remaining features |
| 19 | Windows support | L | Idea |
| 20 | Linux support | L | Idea |
| 21 | CD+G karaoke export | S–M | Low priority, ignore |
| 22 | 3-2-1 countdown dots after instrumental gaps | S | Done |
| 23 | Help menu content: tutorials and how-tos | M | In progress: first four tutorials done |

## Details

### 1. Undo / redo (S) · Done
⌘Z / ⇧⌘Z for every edit to the lines: typing, start/end times, moves, split, merge, insert, delete,
tap-along (⌘T) and re-align. Quick typing in one line undoes as one step. In the lyrics hint box, ⌘Z
undoes typing there.

### 2. A–B loop (S) · Done
Repeat a stretch while practising a hard part. Works with the speed and key controls.
- ⌘L loops the selected line (or the one playing), with a quarter second of lead-in; ⌘L again stops.
- Right-click > Loop This Line, then Extend Loop to This Line on another line to loop several lines.
- Shift-drag on the timeline to mark any stretch, or set A and B at the playhead (⌃⌘A, ⌃⌘B).
- The loop shows as a shaded A–B band on the timeline; the repeat button shows its times and turns it off.

### 3. Key change, key detection and finer speed steps (S) · Done
**Speed: Done.** 0.5× to 2× in 0.05 steps, slower or faster, with the pitch unchanged. Tortoise and hare
buttons step it, the menu between them has presets, and ⌥⌘- / ⌥⌘= / ⌥⌘0 work from the keyboard. Faster
playback helps when reworking a slow song (country or folk) into a faster genre.

**Key change: Done.** The tuning-fork button in the transport bar (or ⌥⌘[ / ⌥⌘]) moves playback up or down
by up to 12 semitones, vocals and backing together, at the same speed. Playback only; exports keep the
original audio. Plain shifting, so voices sound less natural beyond 2 or 3 semitones.

**Key and range detection: Done.** For people who don't know their key or range. When audio loads, the app
finds the song's key (harmony and sung melody combined, Krumhansl–Kessler profiles) and the vocal's lowest
and highest held notes (pitch tracking), all on-device in under a second. The key panel shows both before
and after the key change, which typical voice types the range fits, and the key and scale to set in a live
pitch-correction plugin. The range is most reliable from an isolated vocal. `carryme --key <file>` prints the
same.

### 4. Import LRC / SRT / VTT / TTML (S–M) · Done
Open timed lyrics made elsewhere, check them against the audio and fix them, instead of starting from a
transcription. File > Import Timed Lyrics… (⇧⌘I), Load > Timed Lyrics, or drop the file on the window. Keeps
word timings from enhanced LRC, WebVTT karaoke tags and TTML spans, and TTML song parts as sections.
Importing over existing lines can be undone.

### 5. TTML export with an Apple-style lint (S–M) · Done
Export > Apple Music / Distributors – TTML. Song parts become `itunes:songPart` divs, each line a `<p>` with
an `itunes:key`, and each word a timed `<span>` when word times are known (`itunes:timing="Word"`, else
"Line"). Second lines go in Apple's `iTunesMetadata` block: as a transliteration (`xx-Latn`) when the
original is non-Latin and the second lines are Latin, otherwise as a translation.

Before saving, a check lists likely rejection reasons: empty, overlapping or very short lines, lines over
70 characters, repeat markers ("x2"), section labels sung as lines, lines that weren't heard (guessed
timing), extra sung lines, all capitals, line-ending punctuation, and long gaps with no lyrics. Click an
issue to jump to its line, or export anyway. Background vocals aren't marked separately (carryMEok has no
background-vocal lines).

### 6. On-device stem separation (L) · Out of scope
Split a full mix into vocals and instrumental inside the app, so a backing track is always available.

Not a feature for carryMEok. Many other tools already attempt it, and for SUNO songs it is the wrong
approach anyway. A SUNO song is synthesized whole, so a "stem" pulled from it is only an inference of a
stem, and MIDI notes pulled from it may never have been there. A better tool would infer a prompt that can
generate MIDI that fits that space, and would also need to replace some sounds with synthesized samples,
since they may not come from any namable instrument. That is its own app, which may or may not get made
someday. For now, use the stems SUNO or a DAW provides as the backing track.

### 7. Pitch guide from the lead vocal, plus UltraStar and MIDI export (M–L) · Low priority, ignore
Track the melody of the lead vocal and show it as a pitch line to sing against, with your own pitch from
the mic drawn on top; export as an UltraStar song file or MIDI.

The UltraStar and MIDI exports are low priority, ignore too: music videos for a karaoke-tour album will be
made from the lyric video timeline export (#9) instead.

Kept out on purpose. carryMEok exists to help you humanize a machine-made demo, which means learning to
love what makes a voice human: vocal cords detune to move between pitches, and emotion shapes the waver
between high and low. Melodyne could make every note pitch perfect, and a game could score how well you
mimic the rises, falls and effects of better singers, but that won't reclaim the song as yours. It just
reminds you that a machine is grading your singing. It's healthier to sing however you want. If you're not
sure what you want, loop a section (#2) and sing it different ways to comp together, or put your producer
hat on after recording and decide what the vocal needs to sit in the mix.

A pitch meter makes sense in a karaoke game, where you're imitating someone else's performance in front of
an audience. It also assumes the notes are already decided, which isn't true of your own song while you're
still finding it.

### 8. Record a take over the backing track (M) · Low priority, ignore (standalone app)
Record your voice while the backing plays and the lyrics scroll, to try a take before moving to the DAW.

Not for the standalone app. Between GarageBand, Audacity, Reaper and the entry-level versions of the bigger
DAWs, there's no good reason to learn to record in some arbitrary app. Even a smartphone could record in the
background, but a field recorder will sound better: phone mics are usually poor and run through a machine
"enhancement" model. Comping and vocal stacks would clutter the app and blur what carryMEok is for. An easier
path into recording yourself is better served by a DAW plugin version (#18).

### 9. Lyric video timeline for DaVinci Resolve / Final Cut (FCPXML) (M) · Done
Replaces the original idea of rendering a finished MP4. SUNO already makes short lyric clips (vertical,
around 30 seconds, with some animation), so another canned render adds little. Instead, carryMEok hands you
a timeline to build your own video on, to encourage putting real thought into what goes behind the lyrics.

Export > Lyric Video Timeline writes an FCPXML 1.9 file that DaVinci Resolve (File > Import > Timeline) and
Final Cut Pro open as a ready-made timeline:
- the vocals (and backing track) on the audio tracks, linked to the files where they are;
- an editable title for every lyric line, on screen while it is sung, with second lines on their own track;
- markers at each section (Verse, Chorus…);
- an empty first video track, "Your footage here".

Landscape 16:9 or vertical 9:16, at 30 fps. It's plain XML written by carryMEok: no Blackmagic or Apple SDK,
so it stays open source. Titles come in as the editor's standard text titles, to restyle there.

### 10. ASS karaoke `\k` export (S) · Done
Advanced SubStation Alpha with per-word `\kf` timing, so each word fills in as it is sung, for karaoke
players and video tools (Aegisub, VLC, mpv, FFmpeg burn-in). Word-level, not syllable-level (see #14).
Second lines show under each lyric in a smaller style, or replace it, following the export option.

### 11. Full-screen sing-along on a second display, with teleprompter mirror flip (S–M) · Low priority
A large-type view for singing from across the room or on a second screen, with a mirrored option for
teleprompter glass. Kept low because it adds avoidable complexity: window and display management, and
a second set of layout rules. The exports already feed dedicated teleprompter apps. The countdown into
each verse is split out as #22.

### 12. Duets and overlapping lines (M) · Low priority
Lines for different singers, including lines that overlap. Kept low because it complicates the UI a lot,
and stacking and varying your own voice in a DAW is part of the human craft this tool is meant to support.
Revisit if SUNO adds better controls for generating duets.

### 13. Shift a section or the whole song (S) · Low priority, ignore
Move every line in a verse, or the whole song, earlier or later at once, for audio with a different
intro length than the one transcribed.

Kept low because the common case is not a trimmed intro. When SUNO generates a new cover or version of a
song, everything lines up differently and it often brings new ad libs, intros or outros that weren't in
the lyrics. That is effectively a new song, so transcribing it again and fixing it is easier than nudging
it against the old timing. Trimming the start off audio that was already transcribed is the only case a
shift would help, and per-line nudges cover that well enough for now.

### 14. Second lines (transliteration or translation) and syllable timing (M)
**Second lines: Done.** Each lyric line can carry a second line: a Latin transliteration of a non-Latin
script, or a translation. (First declined as paternal; reconsidered, since it's the singer's own choice and
transliterations help them sing lyrics in scripts they don't read fluently.)

- Paste the second text into the Second lines box, or Load… a file. Plain text pairs by verse and row;
  LRC, SRT, VTT or TTML pair by time.
- When rows don't line up with the original, Pair > By Audio times the second text against what was
  heard: the recognized words are romanized on-device (and for Arabic and Hebrew, which leave vowels out,
  compared by consonants), so pairing follows the singing instead of the row order.
- Fix stragglers by typing in each row's second line, or right-click > Move Second Lines Down/Up From Here.
- Right-to-left scripts (Arabic, Hebrew…) are detected per line: they align right and lay out right to
  left in the editor, the karaoke view and RTF/Word exports.
- While playing, show both lines, the original only, or the second line only (⌥⌘L cycles).
- Exports: second lines below each line (LRC repeats the timestamp, the usual way players carry
  translations), instead of the original, or left out.

**Syllable timing: low priority, ignore for now.** It suits English poorly and could confuse people.
Revisit for a future karaoke-tour album.

### 15. Improve A–B loop UI/UX (S–M) · Low priority
The A–B loop (#2) works but feels a little weird to use. There's no clear idea yet of what would make it
better, so it stays as it is until real use suggests something. Kept low because the feature is there and works.

### 16. Track the vocal's musical notes (M) · Low priority, ignore
Turn the lead vocal into notes (pitch and length), the reference a pitch meter (#7) would compare against.
Not needed, for the reasons in #7, and because most new vocalists can't read musical notation, so watching
it would be distracting at best and demotivating at worst.

A machine can sing with elite range and never needs a breath, so it can make lines no person could sing.
People can copy the machine-impossible with studio tricks, but should ask themselves why they want to. A
song might call for an extreme human trick, or something beyond human, but the song should explain why.
"The sheet music told me to" isn't a compelling enough reason.

### 17. Chord detection (M) · Low priority, ignore
Show the chords of the song, the way some karaoke and practice apps do.

Not for carryMEok. Part of what SUNO offers with its synthesized sound is complex style mashups and genre
exploration. Classic singer-songwriter music works well as piano or guitar chord progressions, but
emo-glitch-gothic, chiptune-trap or acid-dungeon-synth don't. Many, if not most, SUNO users can't play
piano or guitar, and plenty of producers can't either. Telling people "these are the chords you should use"
helps them less than letting them fiddle with the MIDI and samples they can find. Chord detection belongs in
a stem separator (see #6), not in this app.

### 18. DAW plugin version of carryMEok (L) · Assess later
Once the remaining proposed features are worked through, assess whether carryMEok can become a DAW plugin
(e.g. AU / VST3), so the timed lyrics scroll in the same place you record, with an easier move from
practising to recording yourself. Recording, comping and vocal stacks stay with the DAW (see #8).

### 19. Windows support (L)
Run carryMEok on Windows. The app is SwiftUI with Apple's speech recognizer, so this means a port: a
cross-platform UI and a local recognizer such as whisper.cpp in place of Apple Speech and WhisperKit, so
transcription still never leaves the computer. The core (alignment, import, export, second lines, key
detection) is plain Swift and could be shared or translated.

### 20. Linux support (L)
The same port as #19 for Linux, with the same constraint: transcription stays on the computer (whisper.cpp
or similar), and nothing from Meta.

### 21. CD+G karaoke export (S–M) · Low priority, ignore
CD+Graphics, the format of karaoke discs and the machines that play them. Nobody, including the author, is
making CD+G discs anymore. Karaoke-tour album videos will come from the lyric video timeline export (#9).

### 22. 3-2-1 countdown dots after instrumental gaps (S) · Done
When the next line follows an instrumental gap of 5 seconds or more (an intro, a solo, a break), three
pink dots appear in the lyric display and go out one per second, and the line comes in as the last
one goes out. Shorter pauses get no dots. The timing comes from each line's start time, so it follows
the speed and key controls and the A–B loop. The ASS export includes the dots too (a Countdown style
above the lyric); turn them off in the export options.

### 23. Help menu content: tutorials and how-tos (M) · In progress
First batch done (2026-12-02), in `docs/tutorials/` and in the app's Help menu, shown offline in a Help window:
Interface Walkthrough, Much Ado About Localization, Human Washing AI. They are drafts for smg108f to rewrite;
passages marked "In smg108f's words" are theirs. Language Learning with SUNO (added the same day) is smg108f's own essay, word for word. Screenshots come from the snapshot tool
(`--help-page` renders a tutorial itself). Still to come: how-tos for exports and the lyric video.

Fill the Help menu with short guides written for SUNO makers who are new to lyric timing: a first-song
walkthrough (choose vocals, paste lyrics, transcribe, fix, export), plus how-tos for each feature (second
lines, speed and key, A–B loop, the key panel, countdown dots, the distributor check, and which export goes
where). Kept on the Mac, like everything else: a bundled Apple Help book or in-app pages, no web dependency.
Plain words over music jargon, with screenshots made by the snapshot tool so they stay current.
