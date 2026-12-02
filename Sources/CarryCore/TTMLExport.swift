import Foundation

// MARK: - TTML (Apple Music style)

extension Exporter {
    /// TTML in the shape Apple Music and lyric distributors take: song parts as `<div>`s, each line a
    /// `<p>`, each word a timed `<span>` when word times are known. Second lines go in as
    /// transliterations (Latin text for a non-Latin original) or translations.
    public static func ttml(_ project: SongProject, _ o: ExportOptions) -> String {
        let lang = languageTag(project)
        let lines = cues(project, o)
        let wordTimed = !lines.isEmpty && lines.allSatisfy { !$0.words.isEmpty }
        let sectionOf = sectionNames(project)
        let duration = max(project.duration, lines.last?.end ?? 0)

        var keys: [UUID: String] = [:]
        for (i, l) in lines.enumerated() { keys[l.id] = "L\(i + 1)" }

        var x = #"<?xml version="1.0" encoding="UTF-8"?>"# + "\n"
        x += #"<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" xmlns:ttm="http://www.w3.org/ns/ttml#metadata""#
        x += #" itunes:timing="\#(wordTimed ? "Word" : "Line")" xml:lang="\#(lang)">"# + "\n"
        x += "  <head>\n    <metadata>\n"
        x += "      <ttm:title>\(xml(project.title))</ttm:title>\n"
        x += secondLinesMetadata(lines, keys: keys, original: lang, options: o)
        x += "    </metadata>\n  </head>\n"
        x += #"  <body dur="\#(ttmlClock(duration))">"# + "\n"

        // Group lines into divs: one per verse, labelled with its song part when there is one.
        var groups: [(part: String?, lines: [SongLine])] = []
        var lastPart: String?? = .none
        for l in lines {
            let part = sectionOf[l.id].map(songPart)
            if lastPart == .none || part != lastPart! || l.stanzaBreakBefore {
                groups.append((part, []))
                lastPart = .some(part)
            }
            groups[groups.count - 1].lines.append(l)
        }
        for g in groups where !g.lines.isEmpty {
            let part = g.part.map { #" itunes:songPart="\#($0)""# } ?? ""
            x += #"    <div begin="\#(ttmlClock(g.lines[0].start))" end="\#(ttmlClock(g.lines.last!.end))"\#(part)>"# + "\n"
            for l in g.lines {
                let text = o.secondLines == .only ? (l.secondary.flatMap { $0.isEmpty ? nil : $0 } ?? l.text) : l.text
                x += #"      <p begin="\#(ttmlClock(l.start))" end="\#(ttmlClock(l.end))" itunes:key="\#(keys[l.id]!)">"#
                if wordTimed, text == l.text {
                    x += l.words.map { w in
                        #"<span begin="\#(ttmlClock(w.start))" end="\#(ttmlClock(max(w.end, w.start + 0.01)))">\#(xml(w.text))</span>"#
                    }.joined(separator: " ")
                } else {
                    x += xml(text)
                }
                x += "</p>\n"
            }
            x += "    </div>\n"
        }
        x += "  </body>\n</tt>\n"
        return x
    }

    /// Apple's `iTunesMetadata` block carrying second lines, keyed to each line.
    static func secondLinesMetadata(_ lines: [SongLine], keys: [UUID: String], original: String, options o: ExportOptions) -> String {
        guard o.secondLines == .below else { return "" }
        let pairs = lines.compactMap { l -> (String, String)? in
            guard let s = l.secondary?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
            return (keys[l.id]!, s)
        }
        guard !pairs.isEmpty else { return "" }
        // Latin second lines under a non-Latin original are transliterations; otherwise translations.
        let originalNonLatin = lines.contains { TextDirection.isNonLatin($0.text) }
        let secondLatin = pairs.allSatisfy { !TextDirection.isNonLatin($0.1) }
        let base = original.split(separator: "-").first.map(String.init) ?? original
        var x = #"      <iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal">"# + "\n"
        let body = pairs.map { #"          <text for="\#($0.0)">\#(xml($0.1))</text>"# }.joined(separator: "\n") + "\n"
        if originalNonLatin && secondLatin {
            x += "        <transliterations>\n" + #"        <transliteration xml:lang="\#(base)-Latn">"# + "\n" + body
            x += "        </transliteration>\n        </transliterations>\n"
        } else {
            x += "        <translations>\n" + #"        <translation type="subtitle" xml:lang="und">"# + "\n" + body
            x += "        </translation>\n        </translations>\n"
        }
        return x + "      </iTunesMetadata>\n"
    }

    /// The song's language as a BCP 47 tag, e.g. `en` or `ja`.
    static func languageTag(_ project: SongProject) -> String {
        let tag = project.localeIdentifier.replacingOccurrences(of: "_", with: "-")
        return tag.isEmpty ? "und" : tag
    }

    /// The section each sung line belongs to, from the section rows above it.
    static func sectionNames(_ project: SongProject) -> [UUID: String] {
        var out: [UUID: String] = [:]
        var current: String?
        for l in project.lines {
            if l.kind == .section { current = l.text } else if let current { out[l.id] = current }
        }
        return out
    }

    /// Apple's song-part names: Verse, Chorus, PreChorus, Bridge, Intro, Outro, Hook…
    static func songPart(_ name: String) -> String {
        let base = name.lowercased().trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"\s*\d+$"#, with: "", options: .regularExpression)
        let known = ["verse": "Verse", "chorus": "Chorus", "pre-chorus": "PreChorus", "prechorus": "PreChorus",
                     "pre chorus": "PreChorus", "bridge": "Bridge", "intro": "Intro", "outro": "Outro",
                     "hook": "Hook", "refrain": "Chorus", "post-chorus": "PostChorus", "instrumental": "Instrumental"]
        if let k = known[base] { return k }
        return base.split(whereSeparator: { $0 == " " || $0 == "-" }).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }

    /// `HH:MM:SS.mmm`.
    static func ttmlClock(_ t: Double) -> String {
        let ms = Int((max(t, 0) * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d", ms / 3_600_000, (ms / 60_000) % 60, (ms / 1000) % 60, ms % 1000)
    }

    static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - Distributor checks

/// Checks timed lyrics for the usual reasons distributors and Apple Music send them back.
public enum LyricsCheck {
    public struct Issue: Identifiable, Sendable {
        public enum Severity: Int, Sendable, Comparable {
            case note, warning
            public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        }
        public let id = UUID()
        public var severity: Severity
        /// The line it's about, if any.
        public var lineID: UUID?
        public var message: String
    }

    public static func run(_ project: SongProject, options o: ExportOptions = .init()) -> [Issue] {
        var issues: [Issue] = []
        let lines = project.sungLines.filter { !(o.skipUnheardLines && $0.isUnheard) }.sorted { $0.start < $1.start }
        if lines.isEmpty { return [Issue(severity: .warning, lineID: nil, message: "There are no lines to export.")] }
        func add(_ s: Issue.Severity, _ l: SongLine?, _ m: String) { issues.append(Issue(severity: s, lineID: l?.id, message: m)) }
        func quote(_ l: SongLine) -> String {
            let t = l.text.count > 40 ? String(l.text.prefix(38)) + "…" : l.text
            return "“\(t)” (\(TimeFormat.clock(l.start)))"
        }

        // Style notes that tend to apply to many lines are summed up once each.
        var capitals: [SongLine] = [], punctuated: [SongLine] = []
        for (i, l) in lines.enumerated() {
            let text = l.text.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { add(.warning, l, "Empty line at \(TimeFormat.clock(l.start)). Delete it or add the words."); continue }
            if l.end - l.start < 0.3 { add(.warning, l, "\(quote(l)) is on screen for under a third of a second. Check its end time.") }
            if i > 0, l.start < lines[i - 1].end - 0.05 {
                add(.warning, l, "\(quote(l)) starts before the line above ends. Lines shouldn't overlap.")
            }
            if project.duration > 0, l.start > project.duration { add(.warning, l, "\(quote(l)) starts after the song ends.") }
            if l.isUnheard { add(.warning, l, "\(quote(l)) wasn't heard in the audio, so its timing is a guess. Check it, or delete it if it isn't sung.") }
            if l.kind == .extra { add(.note, l, "\(quote(l)) was sung but isn't in your lyrics. Keep it if it belongs.") }
            if text.count > 70 { add(.warning, l, "\(quote(l)) is \(text.count) characters long. Split long lines so they fit on screen.") }
            if text.range(of: #"(?i)\(?\b(x|×)\s?\d\)?\s*$|\(repeat\)|\(\d+x\)"#, options: .regularExpression) != nil {
                add(.warning, l, "\(quote(l)) uses a repeat marker. Write each repeat out as its own timed line.")
            }
            if text.range(of: #"^\[.*\]$|^\(?(verse|chorus|bridge|intro|outro|hook)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
                add(.warning, l, "\(quote(l)) looks like a section label. Labels go in [brackets] on their own row, not as a sung line.")
            }
            if text.count > 6, text == text.uppercased(), text != text.lowercased() { capitals.append(l) }
            if let last = text.last, ",.;:".contains(last), !text.hasSuffix("...") { punctuated.append(l) }
            if i > 0, l.start - lines[i - 1].end > 15 {
                add(.note, l, "There are \(Int(l.start - lines[i - 1].end)) seconds with no lyrics before \(quote(l)). Fine for an instrumental break; check nothing sung is missing.")
            }
        }
        func summary(_ ls: [SongLine], one: String, many: String, advice: String) {
            guard let first = ls.first else { return }
            add(.note, first, ls.count == 1 ? "\(quote(first)) \(one). \(advice)"
                : "\(ls.count) lines \(many), starting with \(quote(first)). \(advice)")
        }
        summary(capitals, one: "is all capitals", many: "are all capitals",
                advice: "Most stores ask for normal capitalization.")
        summary(punctuated, one: "ends with a comma, period or similar", many: "end with a comma, period or similar",
                advice: "Most stores ask you to leave off line-ending punctuation except ? and !. It's your call; some keep it for phrasing.")
        if !lines.contains(where: { !$0.words.isEmpty }) {
            add(.note, nil, "No word timings, so the TTML will be timed by line only.")
        }
        return issues.sorted { $0.severity > $1.severity }
    }
}

// MARK: - ASS karaoke

extension Exporter {
    /// Advanced SubStation Alpha with `\kf` word timing: each word fills in as it is sung. Second
    /// lines show under the lyric in a smaller style.
    public static func ass(_ project: SongProject, _ o: ExportOptions) -> String {
        var x = """
        [Script Info]
        ; Made with carryMEok
        Title: \(project.title)
        ScriptType: v4.00+
        PlayResX: 1920
        PlayResY: 1080
        WrapStyle: 0
        ScaledBorderAndShadow: yes

        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Lyric,Helvetica Neue,72,&H0000C8FF,&H00FFFFFF,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,4,2,2,80,80,170,1
        Style: Second,Helvetica Neue,52,&H00E0E0E0,&H00E0E0E0,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,3,2,2,80,80,90,1
        Style: Countdown,Helvetica Neue,60,&H00A15EFF,&H00A15EFF,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,3,2,2,80,80,270,1

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text

        """
        let lines = cues(project, o)
        if o.countdown {
            // The dots go out one per second: "● ● ●", "● ●", "●", then the line comes in.
            for s in Countdown.entries(lines) {
                for n in stride(from: Countdown.dotCount, through: 1, by: -1) {
                    let from = s - Double(n), to = s - Double(n - 1)
                    guard to > 0 else { continue }
                    let dots = Array(repeating: "●", count: n).joined(separator: " ")
                    x += "Dialogue: 0,\(assClock(from)),\(assClock(to)),Countdown,,0,0,0,,\(dots)\n"
                }
            }
        }
        for l in lines {
            let second = l.secondary?.trimmingCharacters(in: .whitespaces).nilIfEmpty
            let start = assClock(l.start), end = assClock(l.end)
            if o.secondLines == .only, let second {
                x += "Dialogue: 0,\(start),\(end),Lyric,,0,0,0,,\(assText(second))\n"
                continue
            }
            x += "Dialogue: 0,\(start),\(end),Lyric,,0,0,0,,\(karaoke(l))\n"
            if o.secondLines == .below, let second {
                x += "Dialogue: 0,\(start),\(end),Second,,0,0,0,,\(assText(second))\n"
            }
        }
        return x
    }

    /// The line's words with `\kf` durations in centiseconds, gaps included, so the fill follows
    /// the singing.
    static func karaoke(_ l: SongLine) -> String {
        guard !l.words.isEmpty else { return assText(l.text) }
        var out = ""
        var cursor = Int((l.start * 100).rounded())  // centiseconds accounted for so far
        for (i, w) in l.words.enumerated() {
            let ws = Int((w.start * 100).rounded())
            if ws > cursor { out += "{\\k\(ws - cursor)}"; cursor = ws }
            // A word fills until the next one starts, unless there's a real pause before it.
            var end = Int((max(w.end, w.start) * 100).rounded())
            if i + 1 < l.words.count {
                let next = Int((l.words[i + 1].start * 100).rounded())
                if next - end <= 30 { end = next }
            }
            let length = max(end - cursor, 1)
            out += "{\\kf\(length)}" + assText(w.text) + (i + 1 < l.words.count ? " " : "")
            cursor += length
        }
        return out
    }

    /// `H:MM:SS.cc`.
    static func assClock(_ t: Double) -> String {
        let cs = Int((max(t, 0) * 100).rounded())
        return String(format: "%d:%02d:%02d.%02d", cs / 360_000, (cs / 6000) % 60, (cs / 100) % 60, cs % 100)
    }

    /// Braces start override tags in ASS, so swap them for parentheses.
    static func assText(_ s: String) -> String {
        s.replacingOccurrences(of: "{", with: "(").replacingOccurrences(of: "}", with: ")")
            .replacingOccurrences(of: "\n", with: "\\N")
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
