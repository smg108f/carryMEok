<!-- DRAFT: written by Claude for smg108f to rewrite in their own voice. Screenshots come from the app's
snapshot tool (Sources/CarryMEok/Snapshot.swift); regenerate them when the interface changes. -->

# Interface Walkthrough

The quick start: from a song file to timed lyrics in a few minutes. Each step links to a deeper dive for when
you want it. Most people will skip those and start pressing buttons, which is fine. Come back when something
puzzles you.

![The carryMEok window, part way through a song](img/main-window.png)

## 1. Choose the vocals

Click **Choose…** next to **Vocals**, or drop an audio file on the window. WAV, AIFF, MP3 and M4A all work.

An isolated lead vocal gives the best timing. A full mix works too, just a little less precisely. If you have
the instrumental, choose it as **Backing** and it plays along in sync. See
[Human Washing AI](human-washing-ai.md) for getting vocals and instrumentals out of SUNO.

## 2. Add your lyrics (optional, recommended)

Paste them into **Lyrics hint**, or use **Load** to open a text or Markdown file. Your lyrics steer the result:
you get your wording and your line breaks, timed to the recording.

- A blank line starts a new verse.
- `[verse]`, `[chorus]` and similar markers become section headings.

Without lyrics, the lines come straight from what was heard.

## 3. Pick an engine and transcribe

Under **Engine**, pick one of the three. Each runs entirely on your Mac.

- **Apple (built in):** fast, about 45 languages.
- **WhisperKit:** about 100 languages, slower, very accurate on sung English.
- **Omnilingual ASR (Meta):** about 1,600 languages, for everything the others don't cover.

Leave **Language** on Automatic unless the guess is wrong. Then press **Transcribe**. The first time you use
a WhisperKit or Omnilingual model it downloads once; after that, nothing leaves your Mac. Which engine to pick
and why there are three is in [Much Ado About Localization](much-ado-about-localization.md).

## 4. Check it while it plays

Press Space (or ⌘Return) to play.

- The line being sung is shown large, each word lighting up in pink as it's sung.
- The list below follows along. Click any line to select it, or its ▶ button to play from there.
- The timeline shows every line as a block over the waveform, so a misplaced line stands out.

Each line has a mark at its right: ✓ heard, ⚠︎ only partly heard, **?** not heard (its time is a guess), and
**+** sung but not in your lyrics. Keep, edit or delete the + lines.

## 5. Fix what's off

- **Retype a word:** click into the line and type.
- **Move a line:** right-click it for Move Earlier / Later, or press the ⇥ button to start it at the playhead.
- **Tap along:** select a line, play, and press ⌘T as each line starts. The next line is selected for you.
- **Split, merge, insert or delete:** right-click a line.
- **Undo** anything with ⌘Z.

If you edit the lyrics hint afterwards, **Re-align** lines it up again without listening to the song again.

## 6. Practise

The transport bar has the practice tools:

- **Speed** (the tortoise and hare): 0.5× to 2× without changing the pitch.
- **Key** (the tuning fork): shift playback up or down, and see the song's key and your vocal range.
- **Loop** (the repeat arrows): ⌘L loops the selected line.
- **Mute vocals** (the microphone): sing along to the backing track.

How to use them to learn a whole song is in [Human Washing AI](human-washing-ai.md).

## 7. Export

The export menu at the top right of the window has every format, grouped by where it's going.

- **Elgato Prompter:** text, RTF, Word or Markdown scripts for a teleprompter.
- **Timed:** SRT and WebVTT subtitles, LRC for karaoke players, ASS for karaoke videos.
- **Video:** a lyric video timeline for DaVinci Resolve or Final Cut Pro.
- **Apple Music and Distributors:** TTML, plus **Check Lyrics for Distributors…**, which flags what stores
  are likely to reject.

![The distributor check](img/check-lyrics.png)

**Save Project** (⌘S) keeps everything, including your fixes, in a `.carryme` file.

## 8. Settings

The gear next to the export menu, or carryMEok > Settings… (⌘,), sets the accent color and where speech models
are stored. You can keep the models on an external drive; a fast SSD is best.

![Settings](img/settings.png)

## Next

- [Much Ado About Localization](much-ado-about-localization.md): engines, languages and second lines.
- [Language Learning with SUNO](language-learning-with-suno.md): songcraft and languages, with a machine for a teacher.
- [Human Washing AI](human-washing-ai.md): from a SUNO track to singing the whole song yourself.
