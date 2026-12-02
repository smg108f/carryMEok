<!-- DRAFT: written by Claude for smg108f to rewrite in their own voice, except the passage marked
"In smg108f's words", which is theirs as they wrote it. SUNO's menus change often; check the SUNO steps
against the current site before publishing. -->

# Human Washing AI

A machine made the demo. You're going to sing it. This tutorial goes from getting the audio out of SUNO to
singing every verse yourself, not just the chorus.

## Why bother

*In smg108f's words:*

> religious nones don't tend to practice singing through all of songs and most pop songs only encouraging
> audience participation on the chorus, but it's possible to learn and probably worth it. we just might need
> some assistive helps which aren't that uncommon even in the click-tracking professional world.

Professional singers practise with aids all the time: click tracks, guide vocals, slowed-down rehearsal mixes,
lyric monitors. Using them isn't cheating. carryMEok gives you the same kind of help, and none of it grades you.
There's no pitch meter or score here on purpose: the point is your voice, not how close you get to the machine's.

## 1. Get the audio out of SUNO

What you want, best first:

1. **The vocal stem and the instrumental stem.** The isolated vocal gives the most precise timing, and the
   instrumental is what you'll sing over.
2. **The full mix**, if stems aren't available. carryMEok can time a full mix, a little less precisely.

In SUNO, open the song's **⋯** menu and look under **Download**. Audio (MP3) and video downloads are available
to everyone; WAV and **stems** depend on your plan. Download the stems as WAV if you can. (SUNO renames and moves
these often, so check its help pages if they aren't where this says.)

Keep the lyrics you gave SUNO, too. Copy them into a text file, or paste them straight into carryMEok.

## 2. Time the lyrics

Follow steps 1 to 5 of the [Interface Walkthrough](interface-walkthrough.md):

- **Vocals:** the vocal stem (or the full mix).
- **Backing:** the instrumental stem.
- **Lyrics hint:** the lyrics.

Transcribe, then play it through once and fix anything that's off. Save the project (⌘S) so the work is kept.

## 3. Learn it a piece at a time

### Loop the hard part

Select a line and press ⌘L to loop it, with a quarter second of lead-in. To loop a whole verse, right-click its
last line and choose **Extend Loop to This Line**. ⌘L again stops the loop.

![A loop over two lines, at 0.8× speed](img/loop.png)

### Slow it down

The speed menu (the tortoise and hare) goes from 0.5× to 2× in small steps without changing the pitch. Start a
fast verse at 0.7× or 0.8×, and nudge it up (⌥⌘=) as it settles in. ⌥⌘0 goes back to normal.

### Move it to your key

If the song sits too high or too low for you, shift it with the tuning fork (⌥⌘[ and ⌥⌘]). The same panel shows
the song's key and the lowest and highest notes sung, before and after the shift, so you can see whether it now
fits your range. It also gives the key and scale to set if you use a live pitch-correction plugin.

![The key panel, two semitones down](img/key-panel.png)

Small shifts sound natural. Past two or three semitones the voice starts to sound processed, which is fine for
practice.

### Know when to come back in

After a long instrumental stretch (an intro, a solo, a break), three dots appear in the big display and go out
one per second. The line starts as the last one goes out. No more guessing your entry from the drums.

![The countdown dots before the next line](img/countdown.png)

### Read ahead

The big display shows the line before and the line after the one being sung, and each word lights up as it's
sung. If the song is in a language you're learning, add a translation or transliteration as second lines (see
[Much Ado About Localization](much-ado-about-localization.md)).

## 4. Sing over the backing

When a verse feels comfortable, turn the machine voice off: the microphone button in the transport bar mutes the
vocals (⌥⌘V), leaving just the instrumental. Sing it yourself, with the words still lighting up in time.

A gentle path:

1. Sing along with the vocals on, at a slower speed.
2. Mute the vocals, same speed.
3. Bring the speed back to 1×.
4. Drop the loop and sing the whole song through.

## 5. Take it further

Once you can sing it, record your take in your recording app or DAW over the instrumental. That's the human
version: your breath, your phrasing, your mistakes worth keeping. carryMEok's exports can then follow the song
out into the world: lyric videos for DaVinci Resolve or Final Cut, TTML for Apple Music, LRC and SRT for
everything else.

Back to the [Interface Walkthrough](interface-walkthrough.md).
