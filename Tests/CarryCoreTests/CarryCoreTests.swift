import AVFoundation
import Foundation
import Testing
@testable import CarryCore

/// Fake recognizer output: each word lasts 0.4 s, starting at `start`, 0.1 s apart.
func heard(_ text: String, from start: Double) -> [TimedWord] {
    text.split(separator: " ").enumerated().map { i, w in
        TimedWord(text: String(w), start: start + Double(i) * 0.5, end: start + Double(i) * 0.5 + 0.4)
    }
}

@Suite struct LyricsHintTests {
    @Test func parsesFrontMatterSectionsAndVerses() {
        let hint = LyricsHint(parsing: """
        ---
        title: "Test Song"
        media-language: en-GB
        ---
        [verse]
        one two three
        four five

        six seven
        [outro]
        """)
        #expect(hint.metadata["title"] == "Test Song")
        #expect(hint.languageTag == "en-GB")
        #expect(hint.entries == [
            .section("verse"),
            .line(text: "one two three", stanzaBreakBefore: false),
            .line(text: "four five", stanzaBreakBefore: false),
            .line(text: "six seven", stanzaBreakBefore: true),
            .section("outro"),
        ])
    }

    @Test func plainTextWithoutFrontMatter() {
        let hint = LyricsHint(parsing: "hello there\n\n# Chorus\nla la")
        #expect(hint.metadata.isEmpty)
        #expect(hint.entries.count == 3)
        #expect(hint.entries[1] == .section("Chorus"))
    }
}

@Suite struct AlignerTests {
    @Test func linesTakeTheTimesTheyWereSungAt() {
        let hint = LyricsHint(parsing: "hello darkness my old friend\nI've come to talk")
        let rec = heard("Hello darkness, my old friend.", from: 2) + heard("I've come to talk.", from: 10)
        let (lines, report) = Aligner.align(hint: hint, recognized: rec, duration: 20)
        #expect(lines.count == 2)
        #expect(abs(lines[0].start - 2) < 0.001)
        #expect(abs(lines[1].start - 10) < 0.001)
        #expect(report.heard == report.lyricWords)
    }

    @Test func mishearingsAndSplitWordsStillLineUp() {
        let hint = LyricsHint(parsing: "is under quick sands\nnot calm not calm")
        let rec = heard("is under quicksands", from: 1) + heard("not come not come", from: 5)
        let (lines, _) = Aligner.align(hint: hint, recognized: rec, duration: 10)
        #expect(lines.map(\.text) == ["is under quick sands", "not calm not calm"])
        #expect(abs(lines[1].start - 5) < 0.001)
        // "quick" and "sands" share the time of "quicksands".
        #expect(lines[0].words[2].start >= 2.0 && lines[0].words[3].end <= 2.41)
    }

    @Test func extraSungPhraseBecomesItsOwnLine() {
        let hint = LyricsHint(parsing: "leave all the rest\nrest rest what's that")
        let rec = heard("leave all the rest", from: 0) + heard("rest rest rest rest", from: 3) + heard("rest rest what's that", from: 6)
        let (lines, report) = Aligner.align(hint: hint, recognized: rec, duration: 10)
        #expect(report.extraLines == 1)
        #expect(lines.map(\.kind) == [.lyric, .extra, .lyric])
        #expect(abs(lines[2].start - 6) < 0.001)
        #expect(lines[0].end < 2)
    }

    @Test func unheardLinesAreFlaggedAndOrdered() {
        let hint = LyricsHint(parsing: "first line here\nnobody sang this one\nlast line here")
        let rec = heard("first line here", from: 0) + heard("last line here", from: 10)
        let (lines, report) = Aligner.align(hint: hint, recognized: rec, duration: 15)
        #expect(lines[1].isUnheard)
        #expect(report.unheardLines == 1)
        #expect(lines[1].start >= lines[0].end && lines[1].end <= lines[2].start)
    }

    @Test func withoutHintLinesBreakAtSentencesAndPauses() {
        let rec = heard("one two three.", from: 0) + heard("four five", from: 5)
        let lines = Aligner.linesFromTranscript(rec)
        #expect(lines.map(\.text) == ["one two three.", "four five"])
        #expect(lines[1].stanzaBreakBefore)
    }
}

@Suite struct ExportTests {
    func sample() -> SongProject {
        let hint = LyricsHint(parsing: "[chorus]\nhello there\n\ngeneral kenobi")
        let rec = heard("hello there", from: 1) + heard("general kenobi", from: 65)
        let (lines, _) = Aligner.align(hint: hint, recognized: rec, duration: 70)
        return SongProject(title: "Demo", lines: lines, recognized: rec, duration: 70)
    }

    @Test func srt() {
        let srt = Exporter.srt(sample(), .init())
        #expect(srt.hasPrefix("1\n00:00:01,000 --> 00:00:02,"))
        #expect(srt.contains("2\n00:01:05,000 --> "))
        #expect(!srt.contains("chorus"))
    }

    @Test func prompterText() {
        var o = ExportOptions()
        #expect(Exporter.prompterText(sample(), o) == "[CHORUS]\nhello there\n\ngeneral kenobi\n")
        o.includeSections = false
        o.includeTimestamps = true
        #expect(Exporter.prompterText(sample(), o) == "(0:01) hello there\n\n(1:05) general kenobi\n")
    }

    @Test func lrc() {
        let lrc = Exporter.lrc(sample(), .init())
        #expect(lrc.contains("[00:01.00]hello there\n"))
        #expect(lrc.contains("[01:05.00]general kenobi\n"))
    }

    @Test func richFormatsAreProduced() throws {
        let rtf = try Exporter.data(for: sample(), format: .prompterRTF)
        #expect(String(decoding: rtf.prefix(5), as: UTF8.self) == "{\\rtf")
        let docx = try Exporter.data(for: sample(), format: .prompterWord)
        #expect(docx.prefix(2) == Data("PK".utf8)) // a zip container
    }

    @Test func projectRoundTripsWithRelativeAudioPath() throws {
        var p = sample()
        p.audioPath = "/songs/demo/vocals.wav"
        p.backingPath = "/songs/demo/stems/instrumental.wav"
        let rel = p.relativized(to: URL(fileURLWithPath: "/songs/demo"))
        #expect(rel.audioPath == "vocals.wav")
        #expect(rel.backingPath == "stems/instrumental.wav")
        let back = try Exporter.loadProject(Exporter.projectJSON(rel))
        #expect(back.lines == p.lines)
        #expect(back.audioURL(relativeTo: URL(fileURLWithPath: "/elsewhere"))?.path == "/elsewhere/vocals.wav")
        #expect(back.backingURL(relativeTo: URL(fileURLWithPath: "/elsewhere"))?.path == "/elsewhere/stems/instrumental.wav")
    }

    @Test func olderProjectsWithoutBackingStillOpen() throws {
        let json = String(decoding: try Exporter.projectJSON(sample()), as: UTF8.self)
        #expect(!json.contains("backingPath"))
        #expect(try Exporter.loadProject(Data(json.utf8)).backingPath == nil)
    }
}

@Suite struct EditingTests {
    @Test func timeFormat() {
        #expect(TimeFormat.clock(65.326) == "1:05.33")
        #expect(TimeFormat.parse("1:05.33") == 65.33)
        #expect(TimeFormat.parse("12.5") == 12.5)
        #expect(TimeFormat.parse("x") == nil)
    }

    @Test func editingTextKeepsLineTiming() {
        var line = SongLine(text: "a b c", start: 1, end: 4,
                            words: SongLine.spread(["a", "b", "c"], from: 1, to: 4, timing: .heard))
        line.setText("a b c d")
        #expect(line.words.count == 4)
        #expect(abs(line.words.first!.start - 1) < 0.001 && abs(line.words.last!.end - 4) < 0.001)
        line.setText("x y z w")
        #expect(line.words.map(\.text) == ["x", "y", "z", "w"])
    }
}

@Suite struct LanguageLabelTests {
    @Test func labelsUseNativeThenEnglishName() {
        #expect(LanguageOption.label(for: "en-US") == "English (en-US)")
        #expect(LanguageOption.label(for: "fr-FR") == "Français (French, fr-FR)")
        #expect(LanguageOption.label(for: "de-DE") == "Deutsch (German, de-DE)")
        #expect(LanguageOption.label(for: "ja-JP") == "日本語 (Japanese, ja-JP)")
    }
}

@Suite struct WhisperTests {
    @Test func languageCodesAndLabels() {
        #expect(WhisperEngine.whisperCode(for: "en-US") == "en")
        #expect(WhisperEngine.whisperCode(for: "fr") == "fr")
        #expect(WhisperEngine.whisperCode(for: "xx-YY") == nil)
        #expect(WhisperEngine.languages.contains { $0.label == "Français (French, fr)" })
        #expect(WhisperEngine.languages.count >= 99)
    }

    @Test func nonSpeechMarkersAreDropped() {
        for marker in ["[MUSIC]", "(music)", "[BLANK", "_AUDIO]", "<|en|>", "♪"] {
            #expect(WhisperEngine.isNonSpeechMarker(marker))
        }
        #expect(!WhisperEngine.isNonSpeechMarker("problems,"))
    }

    @Test func modelsHaveADefault() {
        #expect(WhisperModel.named("nope").variant == WhisperModel.defaultVariant)
        #expect(WhisperModel.named("tiny").label == "Tiny · 75 MB")
    }

    @Test func projectsRecordTheEngine() throws {
        var p = SongProject(title: "x")
        p.engine = .whisper
        p.whisperModel = "small"
        let back = try Exporter.loadProject(Exporter.projectJSON(p))
        #expect(back.engine == .whisper && back.whisperModel == "small")
        // Projects saved before engines existed still open.
        let old = #"{"formatVersion":1,"title":"x","localeIdentifier":"en-US","lyricsHint":"","lines":[],"recognized":[],"duration":0}"#
        #expect(try Exporter.loadProject(Data(old.utf8)).engine == nil)
    }
}

@Suite struct EditHistoryTests {
    @Test func undoAndRedo() {
        var h = EditHistory<[Int]>()
        var v = [1]
        h.record(v, name: "Add"); v.append(2)
        h.record(v, name: "Add"); v.append(3)
        #expect(h.undoName == "Add")
        v = h.undo(v)!; #expect(v == [1, 2])
        v = h.undo(v)!; #expect(v == [1])
        #expect(h.undo(v) == nil)
        v = h.redo(v)!; #expect(v == [1, 2])
        // A new edit clears redo.
        h.record(v, name: "Add"); v.append(9)
        #expect(!h.canRedo)
    }

    @Test func quickEditsWithTheSameKeyUndoTogether() {
        var h = EditHistory<String>()
        let t0 = Date()
        var v = ""
        for (i, c) in "hello".enumerated() {
            h.record(v, name: "Typing", key: "line1", now: t0.addingTimeInterval(Double(i) * 0.2))
            v.append(c)
        }
        h.record(v, name: "Typing", key: "line1", now: t0.addingTimeInterval(10)) // after a pause
        v += "!"
        v = h.undo(v)!; #expect(v == "hello")
        v = h.undo(v)!; #expect(v == "")
    }
}

@Suite struct ImportTests {
    func exported() -> SongProject {
        let hint = LyricsHint(parsing: "[verse]\nhello there friend\nhow are you\n\n[chorus]\nsing it loud")
        let rec = heard("hello there friend", from: 1) + heard("how are you", from: 4) + heard("sing it loud", from: 12)
        let (lines, _) = Aligner.align(hint: hint, recognized: rec, duration: 20)
        return SongProject(title: "Demo", lines: lines, recognized: rec, duration: 20)
    }

    @Test func srtRoundTrip() {
        let lines = Importer.srt(Exporter.srt(exported(), .init()))
        #expect(lines.map(\.text) == ["hello there friend", "how are you", "sing it loud"])
        #expect(abs(lines[1].start - 4) < 0.002)
        #expect(lines[2].stanzaBreakBefore)
    }

    @Test func lrcRoundTripWithWordTimes() {
        var o = ExportOptions()
        o.lrcWordTimes = true
        let r = Importer.lrc(Exporter.lrc(exported(), o))
        #expect(r.title == "Demo")
        #expect(r.lines.map(\.text) == ["hello there friend", "how are you", "sing it loud"])
        #expect(abs(r.lines[0].words[1].start - 1.5) < 0.011)
    }

    @Test func lrcWithRepeatedTimestampsAndBlankLines() {
        let r = Importer.lrc("[ar:x]\n[00:10.00][00:30.00]chorus line\n[00:05.00]intro line\n[00:20.00]\n[00:25.00]verse two\n")
        #expect(r.lines.map(\.text) == ["intro line", "chorus line", "verse two", "chorus line"])
        #expect(r.lines.map(\.start) == [5, 10, 25, 30])
        #expect(r.lines[2].stanzaBreakBefore && !r.lines[3].stanzaBreakBefore)
    }

    @Test func vttWithKaraokeTags() {
        let lines = Importer.vtt("""
        WEBVTT

        NOTE made somewhere else

        intro
        00:01.000 --> 00:03.000 align:center
        <c>hello</c> <00:00:02.000><c>world</c>
        """)
        #expect(lines.count == 1)
        #expect(lines[0].text == "hello world")
        #expect(lines[0].words.map(\.start) == [1, 2])
    }

    @Test func ttmlWithSectionsAndSpans() {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal">
          <head><metadata><ttm:title xmlns:ttm="http://www.w3.org/ns/ttml#metadata">Song</ttm:title></metadata></head>
          <body><div itunes:songPart="Verse">
            <p begin="00:01.000" end="00:03.000"><span begin="1s" end="1.5s">hello</span> <span begin="1.5s" end="3s">world</span></p>
          </div><div itunes:songPart="Chorus">
            <p begin="10.5s" dur="2s">sing<br/>along</p>
          </div></body></tt>
        """
        let r = Importer.ttml(Data(xml.utf8))
        #expect(r.title == "Song")
        #expect(r.lines.map(\.kind) == [.section, .lyric, .section, .lyric])
        #expect(r.lines[1].words.map(\.start) == [1, 1.5])
        #expect(r.lines[3].text == "sing along" && r.lines[3].end == 12.5 && r.lines[3].stanzaBreakBefore)
    }

    @Test func plainLyricsForTheHint() {
        let text = Importer.plainLyrics(Importer.srt(Exporter.srt(exported(), .init())))
        #expect(text == "hello there friend\nhow are you\n\nsing it loud\n")
    }
}

@Suite struct SecondLineTests {
    /// Two verses: two lines then one line, one second apart.
    func song() -> [SongLine] {
        [SongLine(kind: .section, text: "verse"),
         SongLine(text: "حبيبي يا", start: 1, end: 2),
         SongLine(text: "يا نور العين", start: 3, end: 4),
         SongLine(text: "أنا هنا", start: 6, end: 7, stanzaBreakBefore: true)]
    }

    @Test func rightToLeftDetection() {
        #expect(TextDirection.isRightToLeft("حبيبي"))
        #expect(TextDirection.isRightToLeft("(1:05) שלום"))
        #expect(!TextDirection.isRightToLeft("habibi ya"))
        #expect(!TextDirection.isRightToLeft("12 — ok"))
        #expect(TextDirection.isNonLatin("こんにちは") && !TextDirection.isNonLatin("Ça va, señor"))
    }

    @Test func sungExtrasDontShiftThePairing() {
        var lines = song()
        // An ad lib that isn't in the lyrics, between the verses, carrying the verse break.
        lines.insert(SongLine(kind: .extra, text: "rest rest", start: 4.5, end: 5.5, stanzaBreakBefore: true), at: 3)
        lines[4].stanzaBreakBefore = false
        let (paired, exact) = SecondLines.pairByStructure(lines, with: "habibi ya\nya nour el ain\n\nana hena\n")
        #expect(exact)
        #expect(paired.map(\.secondary) == [nil, "habibi ya", "ya nour el ain", nil, "ana hena"])
    }

    @Test func pairsRowByRowWhenVersesMatch() {
        let (lines, exact) = SecondLines.pairByStructure(song(), with: "[verse]\nhabibi ya\nya nour el ain\n\nana hena\n")
        #expect(exact)
        #expect(lines.map(\.secondary) == [nil, "habibi ya", "ya nour el ain", "ana hena"])
    }

    @Test func pairsByPositionWhenRowsDiffer() {
        // The transliteration put the first verse on one row.
        let (lines, exact) = SecondLines.pairByStructure(song(), with: "habibi ya / ya nour el ain\n\nana hena")
        #expect(!exact)
        #expect(lines[3].secondary == "ana hena")
        #expect(lines[1].secondary != nil || lines[2].secondary != nil)
        // Three rows into two lines: nothing is dropped.
        let (merged, _) = SecondLines.pairByStructure(Array(song()[1...2]), with: "one\ntwo\nthree")
        #expect(merged.compactMap(\.secondary).joined(separator: " / ") == "one / two / three")
    }

    @Test func pairsByTime() {
        let lines = SecondLines.pairByTime(song(), with: [("habibi", 1.1, 1.5), ("ya", 1.6, 1.9), ("ya nour el ain", 3, 4), ("ana hena", 6.2, 6.8)])
        #expect(lines.map(\.secondary) == [nil, "habibi ya", "ya nour el ain", "ana hena"])
    }

    @Test func shiftingFixesOffByOne() {
        var lines = song()
        lines[1].secondary = "ya nour el ain"; lines[2].secondary = "ana hena"
        lines = SecondLines.shift(lines, from: 1, by: 1)
        #expect(lines.map(\.secondary) == [nil, nil, "ya nour el ain", "ana hena"])
        lines = SecondLines.shift(lines, from: 2, by: -1)
        #expect(lines.map(\.secondary) == [nil, "ya nour el ain", "ana hena", nil])
    }

    @Test func pairsByAudioThroughRomanizedWords() {
        // Recognized Arabic, romanized on-device, lines up with a Latin transliteration whose
        // rows don't match the original's (two original lines are one transliterated row).
        let lines = [SongLine(text: "مرحبا", start: 1, end: 1.5), SongLine(text: "سلام", start: 2, end: 2.5)]
        let rec = [TimedWord(text: "مرحبا", start: 1, end: 1.5), TimedWord(text: "سلام", start: 2, end: 2.5)]
        #expect(SecondLines.romanize("سلام").hasPrefix("s"))
        let romanized = rec.map { SecondLines.romanize($0.text) }.joined(separator: "\n")
        let result = SecondLines.pairByAudio(lines, with: romanized, recognized: rec, duration: 3)
        #expect(result != nil && result!.heardShare > 0.9)
        #expect(result!.lines.map(\.secondary) == romanized.split(separator: "\n").map(String.init))
    }

    @Test func arabicMatchesASingersTransliteration() {
        #expect(SecondLines.skeleton("habibi") == SecondLines.skeleton("hbyby"))
        #expect(SecondLines.skeleton("nour") == SecondLines.skeleton("nwr"))
        // The original has three lines; the transliteration has two rows that split differently.
        let lines = [SongLine(text: "حبيبي يا", start: 1, end: 2),
                     SongLine(text: "نور العين", start: 2.2, end: 3.2),
                     SongLine(text: "أنا هنا", start: 4, end: 5)]
        let rec = heard("حبيبي يا نور العين", from: 1) + heard("أنا هنا", from: 4)
        let result = SecondLines.pairByAudio(lines, with: "habibi ya nour el ain\nana hena", recognized: rec, duration: 6)!
        #expect(result.lines[0].secondary == "habibi ya nour el ain")
        #expect(result.lines[2].secondary == "ana hena")
        #expect(result.heardShare > 0.6)
    }

    @Test func carriedOverWhenLinesAreRebuilt() {
        var old = song(); old[1].secondary = "habibi ya"
        let rebuilt = song().map { l -> SongLine in var c = l; c.id = UUID(); return c }
        #expect(SecondLines.carryOver(from: old, to: rebuilt)[1].secondary == "habibi ya")
    }

    @Test func exportsBelowOnlyOrOff() {
        var p = SongProject(title: "t", lines: song(), duration: 10)
        p.lines[1].secondary = "habibi ya"
        var o = ExportOptions()
        #expect(Exporter.prompterText(p, o).contains("حبيبي يا\nhabibi ya\n"))
        #expect(Exporter.srt(p, o).contains("حبيبي يا\nhabibi ya\n"))
        #expect(Exporter.lrc(p, o).contains("[00:01.00]حبيبي يا\n[00:01.00]habibi ya\n"))
        o.secondLines = .only
        let only = Exporter.prompterText(p, o)
        #expect(only.contains("habibi ya") && !only.contains("حبيبي يا") && only.contains("أنا هنا"))
        o.secondLines = .off
        #expect(!Exporter.vtt(p, o).contains("habibi"))
    }

    @Test func secondLinesSurviveSaving() throws {
        var p = SongProject(title: "t", lines: song())
        p.lines[2].secondary = "ya nour el ain"
        p.secondLyrics = "ya nour el ain"
        let back = try Exporter.loadProject(Exporter.projectJSON(p))
        #expect(back.lines[2].secondary == "ya nour el ain" && back.secondLyrics == "ya nour el ain")
    }
}

@Suite struct KeyTests {
    /// A sine melody at 11,025 Hz: each MIDI note held for `seconds`.
    func melody(_ notes: [Int], seconds: Double = 0.4) -> [Float] {
        let sr = KeyDetector.sampleRate
        var out: [Float] = []
        for n in notes {
            let f = 440 * pow(2, Double(n - 69) / 12)
            for i in 0..<Int(sr * seconds) { out.append(Float(0.5 * sin(2 * .pi * f * Double(i) / sr))) }
        }
        return out
    }

    @Test func loadsWholeFile() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("examples/0 Lead Vocals.wav")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let x = try KeyDetector.loadMono(url)
        #expect(abs(Double(x.count) / KeyDetector.sampleRate - 154.9) < 1)
    }

    @Test func pitchAndRangeOfAMelody() {
        // A natural minor, A3 up to E5 and back.
        let notes = [57, 59, 60, 62, 64, 65, 67, 69, 71, 72, 74, 76, 74, 72, 69, 64, 60, 57]
        let pitches = KeyDetector.pitchTrack(melody(notes), sampleRate: KeyDetector.sampleRate)
        #expect(pitches.count > 100)
        let r = KeyDetector.range(of: pitches)
        #expect(r == VocalRange(lowest: 57, highest: 76))
        var hist = [Double](repeating: 0, count: 12)
        for p in pitches { hist[Int(p.rounded()) % 12] += 1 }
        let key = KeyDetector.rankKeys(hist).first?.key
        #expect(key == MusicalKey(tonic: 9, isMinor: true) || key == MusicalKey(tonic: 0, isMinor: false))
    }

    @Test func chromaFindsTheKeyOfChords() {
        // G major: G B D, C E G, D F# A, G B D, mixed as chords.
        let chords = [[55, 59, 62], [60, 64, 67], [62, 66, 69], [55, 59, 62], [55, 59, 62]]
        var x: [Float] = []
        for c in chords {
            let parts = c.map { melody([$0], seconds: 1) }
            x += (0..<parts[0].count).map { i in parts.reduce(0) { $0 + $1[i] } / 3 }
        }
        #expect(KeyDetector.rankKeys(KeyDetector.chromagram(x, sampleRate: KeyDetector.sampleRate)).first?.key
                == MusicalKey(tonic: 7, isMinor: false))
    }

    @Test func plainWords() {
        let k = MusicalKey(tonic: 9, isMinor: true)
        #expect(k.description == "A minor" && k.shifted(by: 2).description == "B minor")
        #expect(k.relative.description == "C major")
        #expect(MusicalKey(tonic: 10, isMinor: false).description == "B♭ major")
        #expect(NoteName.name(midi: 60) == "C4" && NoteName.name(midi: 57) == "A3")
        let r = VocalRange(lowest: 52, highest: 69)
        #expect(r.description == "E3 to A4" && r.spanDescription == "17 semitones, about 1½ octaves")
        #expect(r.fittingVoiceTypes == ["baritone", "tenor"])
        #expect(r.shifted(by: -2).description == "D3 to G4")
    }
}

@Suite struct TTMLAndASSTests {
    func song() -> SongProject {
        let hint = LyricsHint(parsing: "[verse]\nhello there friend\nhow are you\n\n[chorus]\nsing it loud")
        let rec = heard("hello there friend", from: 1) + heard("how are you", from: 4) + heard("sing it loud", from: 12)
        let (lines, _) = Aligner.align(hint: hint, recognized: rec, duration: 20)
        return SongProject(title: "Demo & Co", lines: lines, recognized: rec, duration: 20)
    }

    @Test func ttmlRoundTripsWithSongPartsAndWords() {
        let x = Exporter.ttml(song(), .init())
        #expect(x.contains(#"itunes:timing="Word""#) && x.contains(#"itunes:songPart="Verse""#) && x.contains(#"itunes:songPart="Chorus""#))
        #expect(x.contains("Demo &amp; Co"))
        let back = Importer.ttml(Data(x.utf8))
        #expect(back.title == "Demo & Co")
        #expect(back.lines.filter { $0.kind == .lyric }.map(\.text) == ["hello there friend", "how are you", "sing it loud"])
        #expect(back.lines.filter { $0.kind == .section }.map(\.text) == ["verse", "chorus"])
        #expect(back.lines.first { $0.kind == .lyric }?.words.map(\.start) == [1, 1.5, 2])
    }

    @Test func ttmlSecondLinesAsTransliterationOrTranslation() {
        var p = song()
        p.localeIdentifier = "ar-SA"
        let i = p.lines.firstIndex { $0.kind == .lyric }!
        p.lines[i].text = "مرحبا يا صديقي"
        p.lines[i].secondary = "marhaba ya sadiqi"
        let x = Exporter.ttml(p, .init())
        #expect(x.contains(#"<transliteration xml:lang="ar-Latn">"#) && x.contains(#"<text for="L1">marhaba ya sadiqi</text>"#))
        var q = song()
        q.lines[i].secondary = "hola amigo"
        #expect(Exporter.ttml(q, .init()).contains("<translation "))
        var off = ExportOptions(); off.secondLines = .off
        #expect(!Exporter.ttml(q, off).contains("iTunesMetadata"))
        #expect(Exporter.songPart("pre-chorus") == "PreChorus" && Exporter.songPart("Verse 2") == "Verse")
    }

    @Test func checksFindLikelyRejections() {
        var p = song()
        let ids = p.lines.indices.filter { p.lines[$0].kind == .lyric }
        p.lines[ids[0]].text = "hello there friend (x2)"
        p.lines[ids[1]].start = 1.5  // overlaps the line before
        p.lines[ids[2]].text = "SING IT LOUD,"
        let messages = LyricsCheck.run(p).map(\.message).joined(separator: "\n")
        #expect(messages.contains("repeat marker"))
        #expect(messages.contains("overlap"))
        #expect(messages.contains("all capitals") && messages.contains("line-ending punctuation"))
        #expect(LyricsCheck.run(song()).filter { $0.severity == .warning }.isEmpty)
    }

    @Test func assKaraokeTiming() {
        var p = song()
        let i = p.lines.firstIndex { $0.kind == .lyric }!
        p.lines[i].secondary = "hola amigo"
        let a = Exporter.ass(p, .init())
        #expect(a.contains("[V4+ Styles]") && a.contains("Style: Second,"))
        // Words at 1.0, 1.5, 2.0 (0.4 s each): each fills until the next starts.
        #expect(a.contains("Dialogue: 0,0:00:01.00,0:00:02.80,Lyric,,0,0,0,,{\\kf50}hello {\\kf50}there {\\kf40}friend"))
        #expect(a.contains("Second,,0,0,0,,hola amigo"))
        #expect(Exporter.assText("a {b}") == "a (b)")
    }
}

@Suite struct LyricVideoTests {
    @Test func fcpxmlTimeline() throws {
        let hint = LyricsHint(parsing: "[verse]\nhello there friend\nhow are you\n\n[chorus]\nsing it loud")
        let rec = heard("hello there friend", from: 1) + heard("how are you", from: 4) + heard("sing it loud", from: 12)
        var (lines, _) = Aligner.align(hint: hint, recognized: rec, duration: 20)
        let i = lines.firstIndex { $0.kind == .lyric }!
        lines[i].secondary = "hola amigo"
        let p = SongProject(title: "Demo <1>", lines: lines, recognized: rec, duration: 20)
        let x = Exporter.fcpxml(p, .init(), audio: nil, backing: nil)

        final class Counter: NSObject, XMLParserDelegate {
            var counts: [String: Int] = [:]
            var lanes: [String] = []
            func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                        attributes a: [String: String] = [:]) {
                counts[name, default: 0] += 1
                if name == "title" { lanes.append(a["lane"] ?? "") }
            }
        }
        let parser = XMLParser(data: Data(x.utf8))
        let c = Counter()
        parser.delegate = c
        #expect(parser.parse())
        #expect(c.counts["title"] == 4)          // three lines plus one second line
        #expect(c.lanes.filter { $0 == "2" }.count == 1)
        #expect(c.counts["gap"] == 1 && c.counts["marker"] == 2)
        #expect(x.contains(#"name="Demo &lt;1&gt; – Lyric Video""#))
        // Times are whole frames at 30 fps: "hello there friend" starts at 1 s = frame 30.
        #expect(x.contains(#"offset="3000/3000s" name="hello there friend""#))
        var vertical = ExportOptions(); vertical.videoShape = .vertical
        #expect(Exporter.fcpxml(p, vertical, audio: nil, backing: nil).contains(#"width="1080" height="1920""#))
    }
}

@Suite struct KeyRobustnessTests {
    /// Write samples to a temporary WAV file.
    func wav(_ samples: [Float], rate: Double = 44100) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(samples.count, 1)))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (i, v) in samples.enumerated() { buffer.floatChannelData![0][i] = v }
        if !samples.isEmpty { try file.write(from: buffer) }
        return url
    }

    @Test func silenceShortAndOddAudioDontCrash() async throws {
        let cases: [[Float]] = [
            [],                                                     // empty file
            [Float](repeating: 0, count: 44100 * 3),                // silence
            [Float](repeating: 0.3, count: 44100 * 2),              // DC offset only
            (0..<200).map { _ in Float.random(in: -1...1) },        // a few milliseconds
            (0..<44100 * 2).map { _ in Float.random(in: -1...1) },  // noise
            (0..<44100 * 2).map { i -> Float in i % 2 == 0 ? 1 : -1 },  // Nyquist square wave
            (0..<44100 * 2).map { i -> Float in Float(sin(2 * Double.pi * 20 * Double(i) / 44100)) }, // sub-bass hum
            [Float](repeating: 0, count: 44100 * 20) + (0..<44100 * 3).map { i -> Float in   // long silent intro
                Float(sin(2 * Double.pi * 330 * Double(i) / 44100)) * 0.4 },
        ]
        for c in cases {
            let url = try wav(c)
            let a = try await KeyDetector.analyze(vocals: url, backing: url)
            if let r = a.range { #expect(r.lowest <= r.highest) }
            try? FileManager.default.removeItem(at: url)
        }
    }

    @Test func oddSampleRatesAndSilenceGiveNoKey() async throws {
        for rate in [8000.0, 11025, 22050, 48000, 96000] {
            let url = try wav([Float](repeating: 0, count: Int(rate) * 2), rate: rate)
            let a = try await KeyDetector.analyze(vocals: url, backing: nil)
            #expect(a.songKey == nil && a.vocalKey == nil && a.range == nil)
            try? FileManager.default.removeItem(at: url)
        }
        // A plain tone at an odd rate still analyzes without trouble.
        let tone = (0..<22050 * 3).map { i -> Float in Float(sin(2 * Double.pi * 440 * Double(i) / 22050)) * 0.5 }
        let url = try wav(tone, rate: 22050)
        let a = try await KeyDetector.analyze(vocals: url, backing: nil)
        if let r = a.range { #expect(r.lowest <= r.highest) }
        try? FileManager.default.removeItem(at: url)
    }

    @Test func nanSamplesAreSilence() {
        var x: [Float] = []
        for i in 0..<(11025 * 2) {
            let v: Double = sin(2 * Double.pi * 220 * Double(i) / 11025) * 0.5
            x.append(i % 7 == 0 ? Float.nan : Float(v))
        }
        x = x.map { $0.isFinite ? $0 : 0 }  // what loadMono does
        let track = KeyDetector.pitchTrack(x, sampleRate: 11025)
        #expect(!track.contains { !$0.isFinite })
        #expect(KeyDetector.range(of: [Double.nan, Double.infinity]) == nil)
    }
}

@Suite struct CountdownTests {
    let lines: [SongLine] = [
        SongLine(kind: .section, text: "intro"),
        SongLine(text: "first", start: 12, end: 14),   // 12 s intro: countdown
        SongLine(text: "second", start: 15, end: 17),  // 1 s pause: none
        SongLine(kind: .section, text: "solo"),
        SongLine(text: "third", start: 30, end: 32),   // 13 s solo: countdown
        SongLine(text: "fourth", start: 36, end: 38),  // 4 s pause: none
    ]

    @Test func onlyLongGapsCount() {
        #expect(Countdown.entries(lines) == [12, 30])
    }

    @Test func dotsGoOutOneBySecond() {
        #expect(Countdown.dots(lines, at: 8.9) == nil)
        #expect(Countdown.dots(lines, at: 9) == 3)
        #expect(Countdown.dots(lines, at: 10.5) == 2)
        #expect(Countdown.dots(lines, at: 11.9) == 1)
        #expect(Countdown.dots(lines, at: 12) == nil)
        #expect(Countdown.dots(lines, at: 27.5) == 3)
        #expect(Countdown.dots(lines, at: 34) == nil)
        #expect(Countdown.dots(lines, at: .nan) == nil)
        #expect(Countdown.dots([], at: 1) == nil)
    }

    @Test func assHasTheDotsAndCanLeaveThemOut() {
        let p = SongProject(title: "t", lines: lines)
        let a = Exporter.ass(p, .init())
        #expect(a.contains("Style: Countdown"))
        #expect(a.contains("Dialogue: 0,0:00:09.00,0:00:10.00,Countdown,,0,0,0,,● ● ●"))
        #expect(a.contains("Dialogue: 0,0:00:11.00,0:00:12.00,Countdown,,0,0,0,,●"))
        #expect(a.contains("0:00:27.00,0:00:28.00,Countdown"))
        var o = ExportOptions(); o.countdown = false
        #expect(!Exporter.ass(p, o).contains(",Countdown,"))
    }
}

@Suite struct ColorContrastTests {
    @Test func readableColorsMeetTheMinimum() {
        for c: UInt32 in [0xFF5EA1, 0xFFFF00, 0x23ABA7, 0x000080, 0x9A6BE0, 0xFFFFFF, 0x000000] {
            #expect(ColorContrast.ratio(ColorContrast.readable(c, on: 0xFFFFFF), 0xFFFFFF) >= 4.5)
            #expect(ColorContrast.ratio(ColorContrast.readable(c, on: 0x1E1E1E), 0x1E1E1E) >= 4.5)
        }
        // The Transcribe button: black on the brand teal clears AAA for its semibold label.
        #expect(ColorContrast.ratio(0x23ABA7, 0x000000) >= 7)
        // Already readable: left alone.
        #expect(ColorContrast.readable(0x7A45C8, on: 0xFFFFFF) == 0x7A45C8)
    }

    @Test func parsesHex() {
        #expect(ColorContrast.parse("#23ABA7") == 0x23ABA7)
        #expect(ColorContrast.parse("nope") == nil)
        #expect(ColorContrast.hexString(0x23ABA7) == "#23ABA7")
    }
}

@Suite(.serialized) struct ModelStorageTests {
    @Test func missingCustomFolderIsUnavailableAndNeverCreated() async throws {
        let gone = URL(fileURLWithPath: "/Volumes/carrymeok-test-unplugged-\(UUID().uuidString)/Models")
        UserDefaults.standard.set(gone.path, forKey: WhisperEngine.storageKey)
        defer { UserDefaults.standard.removeObject(forKey: WhisperEngine.storageKey) }
        #expect(!WhisperEngine.isStorageAvailable)
        #expect(WhisperEngine.downloadedModels().isEmpty)
        await #expect(throws: WhisperEngine.StorageError.self) {
            _ = try await WhisperEngine.transcribe(fileAt: URL(fileURLWithPath: "/nonexistent.wav"), model: WhisperModel.named("tiny"), language: "en")
        }
        #expect(!FileManager.default.fileExists(atPath: gone.deletingLastPathComponent().path))
    }

    @Test func movesModelsBetweenFolders() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        let model = a.appendingPathComponent("models/\(WhisperEngine.modelRepo)/openai_whisper-tiny/x.mlmodelc")
        let tok = a.appendingPathComponent("models/openai/whisper-tiny")
        try fm.createDirectory(at: model, withIntermediateDirectories: true)
        try fm.createDirectory(at: tok, withIntermediateDirectories: true)
        try WhisperEngine.moveModels(from: a, to: b)
        #expect(fm.fileExists(atPath: b.appendingPathComponent("models/\(WhisperEngine.modelRepo)/openai_whisper-tiny/x.mlmodelc").path))
        #expect(fm.fileExists(atPath: b.appendingPathComponent("models/openai/whisper-tiny").path))
        #expect(!fm.fileExists(atPath: model.path))
        try? fm.removeItem(at: root)
    }
}

@Suite struct OmnilingualTests {
    /// A tiny SentencePiece file: <s> <pad> </s> <unk> " " h i.
    func vocabulary() throws -> SentencePiece {
        func piece(_ s: String, type: UInt8) -> [UInt8] {
            let t = Array(s.utf8)
            let body: [UInt8] = [0x0A, UInt8(t.count)] + t + [0x18, type]
            return [0x0A, UInt8(body.count)] + body
        }
        var bytes: [UInt8] = []
        for (s, type) in [("<s>", 3), ("<pad>", 3), ("</s>", 3), ("<unk>", 2), (" ", 1), ("h", 1), ("i", 1)] as [(String, UInt8)] {
            bytes += piece(s, type: type)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(bytes).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try SentencePiece(contentsOf: url)
    }

    @Test func ctcFramesBecomeTimedWords() throws {
        let v = try vocabulary()
        #expect(v.pieces.count == 7 && v.pieces[5].text == "h")
        // Frames (20 ms each): blank, h, h, i, blank, space, h, blank, i, i
        let ids = [1, 5, 5, 6, 1, 4, 5, 1, 6, 6]
        let words = OmnilingualEngine.decode(ids.map { ($0, 0.9) }, vocabulary: v, offset: 10)
        #expect(words.map(\.text) == ["hi", "hi"])
        #expect(abs(words[0].start - 10.02) < 1e-9 && abs(words[0].end - 10.08) < 1e-9)
        #expect(abs(words[1].start - 10.12) < 1e-9 && abs(words[1].end - 10.20) < 1e-9)
    }

    @Test func repeatedLettersNeedABlankBetween() throws {
        let v = try vocabulary()
        // "hh" only when a blank separates the two h's.
        #expect(OmnilingualEngine.decode([5, 1, 5].map { ($0, 1) }, vocabulary: v, offset: 0).map(\.text) == ["hh"])
        #expect(OmnilingualEngine.decode([5, 5, 5].map { ($0, 1) }, vocabulary: v, offset: 0).map(\.text) == ["h"])
    }

    @Test func windowsCutAtQuietMoments() {
        // 25 s of tone with a silent gap at 9 s: the first cut lands in the gap.
        var x = (0..<400_000).map { Float(sin(Double($0) * 0.05)) }
        for i in 144_000..<145_000 { x[i] = 0 }
        let cuts = OmnilingualEngine.cutPoints(x)
        #expect(cuts.last == x.count)
        #expect((144_000...145_000).contains(cuts[0]))
        #expect(zip([0] + cuts, cuts).allSatisfy { $1 - $0 <= OmnilingualEngine.window && $1 > $0 })
    }

    @Test func languageTagsAndList() {
        #expect(OmnilingualEngine.tag(for: "eng_Latn") == "en-Latn")
        #expect(OmnilingualEngine.tag(for: "quz_Latn") == "quz-Latn")
        #expect(OmnilingualEngine.languages.count == OmnilingualLanguageList.ids.count)
        #expect(OmnilingualEngine.languages.contains { $0.code == "zu-Latn" })
    }
}

@Suite struct MarkdownHTMLTests {
    @Test func rendersTheTutorialSubset() {
        let md = """
            <!-- DRAFT: a note for the author -->
            # Title

            Some **bold**, *italic* and `code <x>`, with a [link](other.md).

            ![A picture](img/a.png)

            - one
            - two that
              wraps

            1. first
            2. second

            > quoted
            > words

            | A | B |
            | --- | --- |
            | 1 | 2 |
            """
        let html = MarkdownHTML.render(md)
        #expect(!html.contains("DRAFT"))
        #expect(html.contains(#"<h1 id="title">Title</h1>"#))
        #expect(html.contains("<strong>bold</strong>") && html.contains("<em>italic</em>"))
        #expect(html.contains("<code>code &lt;x&gt;</code>"))
        #expect(html.contains(#"<a href="other.md">link</a>"#))
        #expect(html.contains(#"<figure><img src="img/a.png" alt="A picture"></figure>"#))
        #expect(html.contains("<ul><li>one</li><li>two that wraps</li></ul>"))
        #expect(html.contains("<ol><li>first</li><li>second</li></ol>"))
        #expect(html.contains("<blockquote><p>quoted words</p></blockquote>"))
        #expect(html.contains("<tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr>"))
        #expect(!html.contains("---"))
    }

    @Test func theTutorialsRender() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../docs/tutorials")
        for name in ["interface-walkthrough.md", "much-ado-about-localization.md",
                     "language-learning-with-suno.md", "human-washing-ai.md"] {
            let html = MarkdownHTML.render(try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8))
            #expect(html.hasPrefix("<h1"))
            #expect(!html.contains("**") && !html.contains("]("))
            // Every image it shows is in the repo.
            for m in html.matches(of: /src="([^"]+)"/) {
                #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent(String(m.1)).path))
            }
        }
    }
}
