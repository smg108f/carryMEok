import Foundation

/// Text direction helpers, so right-to-left scripts (Arabic, Hebrew…) display and align correctly.
public enum TextDirection {
    /// True when the first letter of `text` is from a right-to-left script.
    public static func isRightToLeft(_ text: String) -> Bool {
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            return isRTLScalar(scalar.value)
        }
        return false
    }

    /// True when `text` has letters outside the Latin script (ignoring digits and punctuation).
    public static func isNonLatin(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.isAlphabetic && !isLatinScalar($0.value) }
    }

    static func isRTLScalar(_ v: UInt32) -> Bool {
        (0x0590...0x08FF).contains(v)        // Hebrew, Arabic, Syriac, Thaana, NKo, Samaritan, Mandaic
            || (0xFB1D...0xFDFF).contains(v) // Hebrew and Arabic presentation forms
            || (0xFE70...0xFEFF).contains(v)
            || (0x10800...0x10FFF).contains(v)
            || (0x1E800...0x1EFFF).contains(v)
    }

    static func isLatinScalar(_ v: UInt32) -> Bool {
        v < 0x0250 || (0x1E00...0x1EFF).contains(v) || (0x2C60...0x2C7F).contains(v) || (0xA720...0xA7FF).contains(v)
    }
}

/// Ways to fill in the second line (transliteration or translation) of each lyric line.
public enum SecondLines {
    /// Pair a second lyrics text with the song's lines by structure: verse by verse when both have
    /// the same number of verses, line by line where the counts match, and proportionally where
    /// they don't. Section markers and front matter in `text` are ignored.
    ///
    /// Returns the lines with `secondary` filled in, and whether every verse paired line for line.
    public static func pairByStructure(_ lines: [SongLine], with text: String) -> (lines: [SongLine], exact: Bool) {
        // Only lines from the lyrics take part: sung extras (e.g. an ad lib "rest, rest, rest")
        // have no counterpart in the second text. A verse break on an extra moves to the next lyric line.
        var primary: [(Int, Bool)] = []
        var pendingBreak = false
        for i in lines.indices where lines[i].kind != .section {
            if lines[i].kind == .extra { pendingBreak = pendingBreak || lines[i].stanzaBreakBefore; continue }
            primary.append((i, lines[i].stanzaBreakBefore || pendingBreak))
            pendingBreak = false
        }
        let primaryVerses = verses(of: primary)
        let hint = LyricsHint(parsing: text)
        var secondTexts: [(String, Bool)] = []
        for case let .line(t, brk) in hint.entries { secondTexts.append((t, brk)) }
        let secondVerses = verses(of: secondTexts.indices.map { ($0, secondTexts[$0].1) })

        var out = lines
        for i in out.indices { out[i].secondary = nil }
        var exact = true

        func pair(_ prim: [Int], _ sec: [Int]) {
            if prim.count != sec.count { exact = false }
            guard !prim.isEmpty, !sec.isEmpty else { return }
            // Each second line goes to the primary line at the same relative position.
            var buckets = [[String]](repeating: [], count: prim.count)
            for (k, si) in sec.enumerated() {
                let target = min(prim.count - 1, Int((Double(k) + 0.5) * Double(prim.count) / Double(sec.count)))
                buckets[target].append(secondTexts[si].0)
            }
            for (k, pi) in prim.enumerated() where !buckets[k].isEmpty {
                out[pi].secondary = buckets[k].joined(separator: " / ")
            }
        }

        if primaryVerses.count == secondVerses.count {
            for (p, s) in zip(primaryVerses, secondVerses) { pair(p, s) }
        } else {
            exact = false
            pair(primaryVerses.flatMap { $0 }, secondVerses.flatMap { $0 })
        }
        return (out, exact)
    }

    /// Give each line the timed text that falls within it (by the midpoint of each timed piece),
    /// e.g. from a second transcription or an imported LRC/SRT of the transliteration.
    public static func pairByTime(_ lines: [SongLine], with pieces: [(text: String, start: Double, end: Double)]) -> [SongLine] {
        var out = lines
        let sung = out.indices.filter { out[$0].kind != .section }.sorted { out[$0].start < out[$1].start }
        guard !sung.isEmpty else { return out }
        var buckets = [Int: [String]]()
        for piece in pieces {
            let mid = (piece.start + piece.end) / 2
            // The last line that starts at or before the midpoint (or the first line).
            let owner = sung.last { out[$0].start <= mid + 0.05 } ?? sung[0]
            let text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { buckets[owner, default: []].append(text) }
        }
        for i in sung { out[i].secondary = buckets[i].map { $0.joined(separator: " ") } }
        return out
    }

    /// Time a second lyrics text against what was heard, then give each line the second lines
    /// heard during it. This is the "second pass" for transliterations whose rows don't match the
    /// original: the recognized words (in Arabic, Cyrillic, kana…) are romanized on-device and the
    /// Latin text is aligned to them, so pairing follows the audio, not the row order.
    /// Returns nil when nothing was recognized.
    public static func pairByAudio(_ lines: [SongLine], with text: String, recognized: [TimedWord],
                                   duration: Double) -> (lines: [SongLine], heardShare: Double)? {
        guard !recognized.isEmpty else { return nil }
        let hint = LyricsHint(parsing: text)
        guard !hint.isEmpty else { return nil }
        // Arabic and Hebrew are mostly written without vowels, so "حبيبي" romanizes to "hbyby"
        // while a singer's transliteration says "habibi". Compare consonant skeletons instead.
        let abjad = recognized.contains { TextDirection.isRightToLeft($0.text) }
        func key(_ word: String) -> String { abjad ? skeleton(word) : word }
        let romanized = recognized.map { word -> TimedWord in
            var w = word
            w.text = romanize(word.text).split(separator: " ").map { key(String($0)) }.joined(separator: " ")
            return w
        }
        // Rebuild the hint with matching keys, keeping its sections and verses.
        var keyed = ""
        var texts: [String] = []
        for entry in hint.entries {
            switch entry {
            case .section(let name): keyed += "[\(name)]\n"
            case let .line(t, brk):
                if brk { keyed += "\n" }
                keyed += Tokenizer.displayWords(t).map(key).joined(separator: " ") + "\n"
                texts.append(t)
            }
        }
        let (timed, report) = Aligner.align(hint: LyricsHint(parsing: keyed), recognized: romanized, duration: duration)
        let timedLyrics = timed.filter { $0.kind == .lyric }
        let pieces = zip(texts, timedLyrics).map { (text: $0, start: $1.start, end: $1.end) }
        let share = report.lyricWords == 0 ? 0 : Double(report.heard + report.approximate) / Double(report.lyricWords)
        return (pairByTime(lines, with: pieces), share)
    }

    /// The consonant outline of a romanized word, for comparing transliterations of scripts that
    /// leave vowels out: no vowels, no inner y or w (often long vowels), no doubled letters.
    /// "habibi" and "hbyby" both become "hbb"; "nour" and "nwr" both become "nr".
    public static func skeleton(_ word: String) -> String {
        let letters = Array(romanize(word).lowercased().filter { $0.isLetter && $0.isASCII })
        guard let first = letters.first else { return word }
        var out: [Character] = [first]
        for c in letters.dropFirst() where !"aeiouyw".contains(c) && c != out.last { out.append(c) }
        if out.count == 1, "aeiou".contains(first), letters.count > 1 {
            // A word that is all vowels ("ya" stays "y"; "ana" keeps its consonant).
            if let c = letters.dropFirst().first(where: { !"aeiou".contains($0) }) { out = [c] }
        }
        return String(out)
    }

    /// Latin letters for any script, without accents, using the system's transliteration tables.
    public static func romanize(_ text: String) -> String {
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
    }

    /// Keep second lines when the main lines are rebuilt (re-aligned or re-transcribed): by row
    /// when the number of sung lines is unchanged, otherwise by time.
    public static func carryOver(from old: [SongLine], to new: [SongLine]) -> [SongLine] {
        let oldSung = old.filter { $0.kind != .section }
        guard oldSung.contains(where: { $0.secondary != nil }) else { return new }
        var out = new
        let newIdx = out.indices.filter { out[$0].kind != .section }
        if newIdx.count == oldSung.count {
            for (i, o) in zip(newIdx, oldSung) { out[i].secondary = o.secondary }
            return out
        }
        let pieces = oldSung.compactMap { l in l.secondary.map { (text: $0, start: l.start, end: l.end) } }
        return pairByTime(out, with: pieces)
    }

    /// Move every second line from `index` on by one row: down (`by: 1`) or up (`by: -1`).
    /// Fixes pairings that are off by a line. Section rows are skipped.
    public static func shift(_ lines: [SongLine], from index: Int, by step: Int) -> [SongLine] {
        var out = lines
        let rows = out.indices.filter { out[$0].kind != .section && $0 >= index }
        guard rows.count > 0 else { return out }
        let texts = rows.map { out[$0].secondary }
        if step > 0 {
            // Push down: the first row empties; the last row's text joins the row before it, so nothing is lost.
            var moved: [String?] = [nil] + texts.dropLast()
            if let last = texts.last ?? nil, rows.count > 0 {
                moved[moved.count - 1] = [moved.last ?? nil, last].compactMap { $0 }.joined(separator: " / ")
            }
            for (r, t) in zip(rows, moved) { out[r].secondary = t }
        } else {
            // Pull up: the first row's text joins the row above it (if any), the rest move up one.
            if let above = out.indices.last(where: { $0 < index && out[$0].kind != .section }), let first = texts.first ?? nil {
                out[above].secondary = [out[above].secondary, first].compactMap { $0 }.joined(separator: " / ")
            }
            let moved: [String?] = Array(texts.dropFirst()) + [nil]
            for (r, t) in zip(rows, moved) { out[r].secondary = t }
        }
        return out
    }

    private static func verses(of items: [(Int, Bool)]) -> [[Int]] {
        var result: [[Int]] = []
        for (i, brk) in items {
            if result.isEmpty || brk { result.append([]) }
            result[result.count - 1].append(i)
        }
        return result
    }
}
