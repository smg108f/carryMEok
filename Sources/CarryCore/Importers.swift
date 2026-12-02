import Foundation

/// Reads timed lyrics made elsewhere (LRC, SRT, WebVTT, TTML) into editable lines.
public enum Importer {
    public enum Failure: LocalizedError {
        case unsupported(String)
        case empty

        public var errorDescription: String? {
            switch self {
            case .unsupported(let ext): "CarryMEok can't import “.\(ext)” files. Use LRC, SRT, VTT or TTML."
            case .empty: "No timed lines were found in that file."
            }
        }
    }

    public static let fileExtensions = ["lrc", "srt", "vtt", "ttml", "xml", "dfxp"]

    public static func isTimedLyrics(_ url: URL) -> Bool { fileExtensions.contains(url.pathExtension.lowercased()) }

    public struct Result: Sendable {
        public var lines: [SongLine]
        public var title: String?
    }

    public static func load(_ url: URL) throws -> Result {
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)
        let result: Result
        switch url.pathExtension.lowercased() {
        case "lrc": result = lrc(text)
        case "srt": result = Result(lines: srt(text))
        case "vtt": result = Result(lines: vtt(text))
        case "ttml", "xml", "dfxp": result = ttml(data)
        default: throw Failure.unsupported(url.pathExtension)
        }
        guard result.lines.contains(where: { $0.kind != .section }) else { throw Failure.empty }
        return result
    }

    /// Plain lyrics (with `[section]` markers and blank lines between verses), e.g. to use as a hint.
    public static func plainLyrics(_ lines: [SongLine]) -> String {
        var out: [String] = []
        for line in lines {
            if line.kind == .section { out.append("[\(line.text)]"); continue }
            if line.stanzaBreakBefore, out.last?.isEmpty == false { out.append("") }
            out.append(line.text)
        }
        return out.joined(separator: "\n") + "\n"
    }

    // MARK: LRC

    public static func lrc(_ text: String) -> Result {
        var title: String?
        struct Entry { var time: Double; var text: String; var words: [TimedWord] }
        var entries: [Entry] = []
        var blankTimes: [Double] = [] // timed empty lines, which clear the display between verses
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            var times: [Double] = []
            // One or more leading [mm:ss.xx] tags (a repeated chorus can list several).
            while line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                let tag = String(line[line.index(after: line.startIndex)..<close])
                line = String(line[line.index(after: close)...])
                if let t = TimeFormat.parse(tag) { times.append(t) }
                else if tag.lowercased().hasPrefix("ti:") { title = String(tag.dropFirst(3)).trimmingCharacters(in: .whitespaces) }
            }
            guard !times.isEmpty else { continue }
            let (plain, words) = enhancedWords(line)
            for t in times {
                if plain.isEmpty { blankTimes.append(t); continue }
                entries.append(Entry(time: t, text: plain, words: words))
            }
        }
        // Lines with several timestamps were added out of order.
        entries.sort { $0.time < $1.time }
        var lines: [SongLine] = []
        for (i, e) in entries.enumerated() {
            let next = i + 1 < entries.count ? entries[i + 1].time : e.time + 4
            let end = e.words.last?.end ?? min(next, e.time + 6)
            var line = SongLine(kind: .lyric, text: e.text, start: e.time, end: max(end, e.time + 0.1))
            line.words = e.words.isEmpty ? SongLine.spread(Tokenizer.displayWords(e.text), from: e.time, to: line.end, timing: .heard) : e.words
            line.stanzaBreakBefore = i > 0 && blankTimes.contains { $0 > entries[i - 1].time && $0 <= e.time }
            lines.append(line)
        }
        markVerseGaps(&lines)
        return Result(lines: lines, title: title)
    }

    /// Enhanced LRC: `<00:01.20>word <00:01.80>word <00:02.40>`.
    static func enhancedWords(_ text: String) -> (String, [TimedWord]) {
        guard text.contains("<") else { return (text.trimmingCharacters(in: .whitespaces), []) }
        var words: [TimedWord] = []
        var plain: [String] = []
        var pendingTime: Double?
        var rest = Substring(text)
        while !rest.isEmpty {
            if rest.hasPrefix("<"), let close = rest.firstIndex(of: ">") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                if let t = TimeFormat.parse(String(tag)) {
                    if var last = words.popLast(), last.end <= last.start { last.end = t; words.append(last) }
                    pendingTime = t
                }
                continue
            }
            let nextTag = rest.firstIndex(of: "<") ?? rest.endIndex
            let chunk = rest[..<nextTag].trimmingCharacters(in: .whitespaces)
            rest = rest[nextTag...]
            guard !chunk.isEmpty else { continue }
            plain.append(chunk)
            let t = pendingTime ?? words.last?.end ?? 0
            words.append(TimedWord(text: chunk, start: t, end: t, timing: .heard))
            pendingTime = nil
        }
        for i in words.indices where words[i].end <= words[i].start {
            words[i].end = i + 1 < words.count ? words[i + 1].start : words[i].start + 0.4
        }
        return (plain.joined(separator: " "), words)
    }

    // MARK: SRT and WebVTT

    public static func srt(_ text: String) -> [SongLine] { cues(text, isVTT: false) }
    public static func vtt(_ text: String) -> [SongLine] { cues(text, isVTT: true) }

    static func cues(_ text: String, isVTT: Bool) -> [SongLine] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var lines: [SongLine] = []
        for block in normalized.components(separatedBy: "\n\n") {
            let rows = block.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard let timingRow = rows.firstIndex(where: { $0.contains("-->") }) else { continue }
            if isVTT, let first = rows.first, first.hasPrefix("NOTE") || first.hasPrefix("STYLE") || first.hasPrefix("REGION") { continue }
            let parts = rows[timingRow].components(separatedBy: "-->")
            guard parts.count == 2,
                  let start = cueTime(parts[0]),
                  let end = cueTime(parts[1].split(separator: " ").first.map(String.init) ?? "") else { continue }
            let body = rows[(timingRow + 1)...].joined(separator: " ")
            let (plain, words) = isVTT ? vttWords(body, start: start) : (stripTags(body), [])
            guard !plain.isEmpty else { continue }
            var line = SongLine(kind: .lyric, text: plain, start: start, end: max(end, start + 0.1))
            line.words = words.isEmpty ? SongLine.spread(Tokenizer.displayWords(plain), from: start, to: line.end, timing: .heard) : words
            if !words.isEmpty, let last = line.words.indices.last { line.words[last].end = max(line.words[last].end, line.end) }
            lines.append(line)
        }
        lines.sort { $0.start < $1.start }
        markVerseGaps(&lines)
        return lines
    }

    /// `00:01:02,345`, `00:01:02.345` or `01:02.345`.
    static func cueTime(_ s: String) -> Double? {
        TimeFormat.parse(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    /// WebVTT karaoke: `<00:00:01.000><c>word</c> <00:00:01.500><c>word</c>`.
    static func vttWords(_ body: String, start: Double) -> (String, [TimedWord]) {
        guard body.contains("<") else { return (body, []) }
        var marked = ""
        var rest = Substring(body)
        while let open = rest.firstIndex(of: "<") {
            marked += rest[..<open]
            guard let close = rest[open...].firstIndex(of: ">") else { break }
            let tag = String(rest[rest.index(after: open)..<close])
            if TimeFormat.parse(tag) != nil { marked += "<\(tag)>" }
            rest = rest[rest.index(after: close)...]
        }
        marked += rest
        if !marked.contains("<") { return (marked.trimmingCharacters(in: .whitespaces), []) }
        let (plain, words) = enhancedWords("<\(TimeFormat.clock(start))>" + marked)
        return (plain, words)
    }

    static func stripTags(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression) // SSA-style {\an8}
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: TTML

    public static func ttml(_ data: Data) -> Result {
        let reader = TTMLReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        var lines = reader.lines
        markVerseGaps(&lines)
        return Result(lines: lines, title: reader.title)
    }

    /// TTML clock values: `00:01:02.345`, `1:02.3`, `62.3s`, `1500ms`, `1.5m`, `0.1h`.
    static func ttmlTime(_ s: String?) -> Double? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let units: [(String, Double)] = [("ms", 0.001), ("h", 3600), ("m", 60), ("s", 1)]
        for (unit, scale) in units where s.hasSuffix(unit) {
            if let v = Double(s.dropLast(unit.count)) { return v * scale }
        }
        return TimeFormat.parse(s)
    }

    final class TTMLReader: NSObject, XMLParserDelegate {
        var lines: [SongLine] = []
        var title: String?
        private var inTitle = false
        private var titleText = ""
        private var section: String?
        private var newDiv = false
        private var p: (start: Double, end: Double)?
        private var pText = ""
        private var span: (start: Double?, end: Double?, text: String)?
        private var words: [TimedWord] = []

        private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }
        private func attr(_ a: [String: String], _ key: String) -> String? {
            a.first { local($0.key).caseInsensitiveCompare(key) == .orderedSame }?.value
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes a: [String: String] = [:]) {
            switch local(name) {
            case "title": inTitle = true; titleText = ""
            case "div":
                newDiv = true
                if let part = attr(a, "songPart") ?? attr(a, "song-part") {
                    section = part
                    lines.append(SongLine(kind: .section, text: part.lowercased(), section: part.lowercased()))
                }
            case "p":
                if let b = ttmlTime(attr(a, "begin")) {
                    let e = ttmlTime(attr(a, "end")) ?? ttmlTime(attr(a, "dur")).map { b + $0 } ?? b + 3
                    p = (b, e)
                    pText = ""
                    words = []
                }
            case "span" where p != nil:
                let b = ttmlTime(attr(a, "begin")), e = ttmlTime(attr(a, "end"))
                span = (b, e, "")
            case "br" where p != nil:
                pText += " "
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inTitle { titleText += string }
            guard p != nil else { return }
            pText += string
            if span != nil { span!.text += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch local(name) {
            case "title":
                inTitle = false
                let t = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty, title == nil { title = t }
            case "span":
                if let s = span, let b = s.start {
                    let text = s.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { words.append(TimedWord(text: text, start: b, end: s.end ?? b + 0.4, timing: .heard)) }
                }
                span = nil
            case "p":
                guard let (b, e) = p else { return }
                let text = pText.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                if !text.isEmpty {
                    var line = SongLine(kind: .lyric, text: text, start: b, end: max(e, b + 0.1),
                                        stanzaBreakBefore: newDiv && lines.contains { $0.kind != .section },
                                        section: section?.lowercased())
                    // Word timing only when every word has its own timed span.
                    if !words.isEmpty, words.count == Tokenizer.displayWords(text).count {
                        line.words = words
                    } else {
                        line.words = SongLine.spread(Tokenizer.displayWords(text), from: b, to: line.end, timing: .heard)
                    }
                    lines.append(line)
                    newDiv = false
                }
                p = nil
            default: break
            }
        }
    }

    // MARK: Helpers

    /// Without explicit verse breaks, treat a long pause between lines as a new verse.
    static func markVerseGaps(_ lines: inout [SongLine], gap: Double = 2.5) {
        if lines.contains(where: \.stanzaBreakBefore) { return }
        var lastEnd: Double?
        for i in lines.indices where lines[i].kind != .section {
            if let lastEnd, lines[i].start - lastEnd >= gap { lines[i].stanzaBreakBefore = true }
            lastEnd = lines[i].end
        }
    }
}
