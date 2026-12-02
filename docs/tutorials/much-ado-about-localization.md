<!-- DRAFT: written by Claude for smg108f to rewrite in their own voice, except the passage marked
"In smg108f's words", which is theirs as they wrote it. -->

# Much Ado About Localization

Why carryMEok has three speech engines, how to choose one, and how second lines let you sing a song in a
language you're still learning.

## Why this matters

*In smg108f's words:*

> my hot take is that while the world has become either infatuated or inflamed with the use of LLMs to generate
> entertainment slop the sacred blessing they have bestowed on the world is an insurance policy against the
> extinction of human languages. while only-english speaking monsters chase after a neuro-linked universal
> language our machine helpers are faithfully preserving the diversity that humans stole from the gods. we are
> abandoning our greatest treasure and insulting and abusing the archivists that know we'd regret these losses
> millenia in the future if we manage to survive that long. making a good song in a language you don't
> understand is difficult, but making a tolerable one to play with language learning is fairly trivial with the
> help of machine-kind.

SUNO will sing in far more languages than most of us speak. carryMEok's job is to make that song something you
can actually learn: every line timed, with a translation or a transliteration under it, slowed down and looped
until your mouth knows the shapes.

## Three engines, one job

Every engine listens to the vocal and writes down what it hears, with a time for each word. They differ in how
many languages they know and how well they hear singing. All three run on your Mac; your audio is never
uploaded.

| | Apple (built in) | WhisperKit | Omnilingual ASR (Meta) |
| --- | --- | --- | --- |
| Languages | about 45 language and region variants | about 100 | about 1,600 |
| Download | none, or a small one from macOS | 75 MB to 1.6 GB, once | 330 MB, once |
| Speed, 2½-minute song | about 2 seconds | 20 to 50 seconds | about 9 seconds |
| Sung English, lead vocal | 98% of lyric words lined up | 100% (Small model) | 90% |

**How to choose:**

1. **Start with Apple** if your language is on its list. It's the fastest and needs no download.
2. **Use WhisperKit** if Apple doesn't have your language, or Apple's result has too many ⚠︎ and ? marks.
   Bigger models are slower and usually more accurate.
3. **Use Omnilingual** for everything else: Cebuano, Zulu, Quechua, Tok Pisin and well over a thousand more.
   It doesn't need to be told the language. It writes plain lowercase words without punctuation, but once your
   lyrics are lined up, your wording is what you see.

Your lyrics matter more than the engine. With a lyrics hint, an engine only has to hear roughly where each word
is; your text supplies the spelling.

`docs/localization-support.csv` in the project lists every language for every engine, with an expected-accuracy
rating, and whether Google Translate offers it (handy for second lines).

## Second lines

A second line sits under each lyric line. Use it for:

- **A translation**, so you know what you're singing.
- **A transliteration**: the same words in letters you can read, like Latin letters for Arabic, Japanese or
  Hindi, so you can sing before you can read the script.

![Second lines: Spanish under the English, in the list and in the big display](img/second-lines.png)

### Adding them

1. Transcribe the song first.
2. Paste the second text into the **Second lines** box, or use **Load…**. Keep the same blank lines between
   verses as your lyrics, one row per line.
3. Choose **Pair > By Rows**. Each row goes under the matching lyric line. Lines that were sung but aren't in
   your lyrics (the **+** lines) are skipped.

If the rows don't match up, **Pair > By Audio** is the other way: it matches a transliteration's words to what
the engine heard, so it works when the two texts are laid out differently. It needs a transliteration (the same
sounds in Latin letters), not a translation. A timed file (LRC, SRT, VTT or TTML) pairs by its own times.

You can fix any single second line by typing in it, right under its lyric.

### Showing them

The menu in the transport bar switches between **Both Lines**, **Original Only** and **Second Line Only**
(⌥⌘L cycles them). Hiding the original script while you practise from the transliteration, then bringing it back,
is a good way to start reading it.

### Right-to-left languages

Arabic, Hebrew, Persian, Urdu and other right-to-left scripts are laid out right to left automatically, in the
list and in the big display. Mixed lines (a right-to-left lyric with a Latin transliteration under
it) each keep their own direction.

### In exports

The export menu's **Options > Second Lines** choice decides what happens to them:

- **Below:** each one on its own line under the original (subtitles, karaoke, the lyric video).
- **Only:** the second line instead of the original.
- **Off:** left out.

TTML for Apple Music stores them the way Apple expects, as translations or transliterations.

## Making a song in a language you're learning

A workflow that works:

1. Write the lyrics in a language you know, and get a machine translation into the one you're learning.
2. Have a native speaker or a teacher look it over if you can. A machine translation is a starting point, not
   gospel.
3. Generate the song in SUNO in the target language.
4. Transcribe it in carryMEok with the target-language lyrics as the hint.
5. Add your original-language lyrics as second lines, or a transliteration if the script is new to you.
6. Practise with the tools in [Human Washing AI](human-washing-ai.md).

Back to the [Interface Walkthrough](interface-walkthrough.md).
