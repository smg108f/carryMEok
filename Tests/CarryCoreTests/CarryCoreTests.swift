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
