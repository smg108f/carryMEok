import AppKit
import Foundation

public enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case prompterText, prompterRTF, prompterWord, markdown, srt, vtt, lrc, ttml, ass, fcpxml, project

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .prompterText: "Elgato Prompter – Plain Text (.txt)"
        case .prompterRTF: "Elgato Prompter – Rich Text (.rtf)"
        case .prompterWord: "Elgato Prompter – Word (.docx)"
        case .markdown: "Markdown (.md)"
        case .srt: "Subtitles – SubRip (.srt)"
        case .vtt: "Subtitles – WebVTT (.vtt)"
        case .lrc: "Karaoke Lyrics (.lrc)"
        case .ttml: "Apple Music / Distributors – TTML (.ttml)"
        case .ass: "Karaoke Subtitles – ASS (.ass)"
        case .fcpxml: "Lyric Video Timeline for DaVinci Resolve / Final Cut (.fcpxml)"
        case .project: "CarryMEok Project (.carryme)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .prompterText: "txt"
        case .prompterRTF: "rtf"
        case .prompterWord: "docx"
        case .markdown: "md"
        case .srt: "srt"
        case .vtt: "vtt"
        case .lrc: "lrc"
        case .ttml: "ttml"
        case .ass: "ass"
        case .fcpxml: "fcpxml"
        case .project: "carryme"
        }
    }
}

public struct ExportOptions: Sendable {
    /// Show `[intro]`, `[chorus]` and so on in prompter scripts.
    public var includeSections = true
    /// Put each line's start time in front of it in prompter scripts, e.g. `(1:05)`.
    public var includeTimestamps = false
    /// Leave out lines whose timing is only a guess because nothing was heard there.
    public var skipUnheardLines = false
    /// In LRC, add per-word times (`<mm:ss.xx>`), which some karaoke players use.
    public var lrcWordTimes = false
    /// Font size for RTF/Word prompter scripts.
    public var fontSize: CGFloat = 36
    /// Frame shape of the lyric video timeline (FCPXML).
    public var videoShape: VideoShape = .landscape
    /// What to do with second lines (transliterations or translations).
    public var secondLines: SecondLineExport = .below
    /// In ASS, show 3-2-1 dots before a line that follows a long instrumental gap.
    public var countdown = true
    public init() {}
}

/// How second lines (transliteration or translation) go into exports.
public enum SecondLineExport: String, CaseIterable, Identifiable, Sendable {
    /// Leave them out.
    case off
    /// Put each one on its own line under the original.
    case below
    /// Use the second line in place of the original (the original where a line has none).
    case only

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: "Leave Out"
        case .below: "Below Each Line"
        case .only: "Instead of the Original"
        }
    }
}

public enum Exporter {
    /// The text rows a line becomes, given the second-line option.
    static func rows(_ line: SongLine, _ o: ExportOptions) -> [String] {
        let second = line.secondary?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let second, !second.isEmpty else { return [line.text] }
        switch o.secondLines {
        case .off: return [line.text]
        case .below: return [line.text, second]
        case .only: return [second]
        }
    }

    /// True when the export shows the original text (so per-word timing still applies).
    static func showsOriginal(_ line: SongLine, _ o: ExportOptions) -> Bool {
        o.secondLines != .only || (line.secondary ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    public static func data(for project: SongProject, format: ExportFormat, options: ExportOptions = .init()) throws -> Data {
        switch format {
        case .prompterText: return Data(prompterText(project, options).utf8)
        case .markdown: return Data(markdown(project, options).utf8)
        case .prompterRTF: return try richText(project, options, type: .rtf)
        case .prompterWord: return try richText(project, options, type: .officeOpenXML)
        case .srt: return Data(srt(project, options).utf8)
        case .vtt: return Data(vtt(project, options).utf8)
        case .lrc: return Data(lrc(project, options).utf8)
        case .ttml: return Data(ttml(project, options).utf8)
        case .ass: return Data(ass(project, options).utf8)
        case .fcpxml:
            return Data(fcpxml(project, options, audio: project.audioURL(relativeTo: nil),
                               backing: project.backingURL(relativeTo: nil)).utf8)
        case .project: return try projectJSON(project)
        }
    }

    // MARK: Prompter scripts

    /// Blocks of lines (verses), each optionally headed by a section name.
    struct Block { var heading: String?; var lines: [SongLine] }

    static func blocks(_ project: SongProject, _ o: ExportOptions) -> [Block] {
        var blocks: [Block] = []
        for line in project.lines {
            if o.skipUnheardLines, line.isUnheard { continue }
            switch line.kind {
            case .section:
                blocks.append(Block(heading: o.includeSections ? line.text : nil, lines: []))
            case .lyric, .extra:
                if blocks.isEmpty || (line.stanzaBreakBefore && !blocks[blocks.count - 1].lines.isEmpty) {
                    blocks.append(Block(heading: nil, lines: []))
                }
                blocks[blocks.count - 1].lines.append(line)
            }
        }
        return blocks.filter { $0.heading != nil || !$0.lines.isEmpty }
    }

    static func prefix(_ line: SongLine, _ o: ExportOptions) -> String {
        o.includeTimestamps ? "(\(shortClock(line.start))) " : ""
    }

    static func shortClock(_ t: Double) -> String {
        let s = Int(max(t, 0).rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    public static func prompterText(_ project: SongProject, _ o: ExportOptions) -> String {
        blocks(project, o).map { b in
            var out: [String] = []
            if let h = b.heading { out.append("[\(h.uppercased())]") }
            for line in b.lines {
                let r = rows(line, o)
                out.append(prefix(line, o) + r[0])
                out += r.dropFirst()
            }
            return out.joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }

    public static func markdown(_ project: SongProject, _ o: ExportOptions) -> String {
        var out = "# \(project.title)\n\n"
        out += blocks(project, o).map { b in
            var parts: [String] = []
            if let h = b.heading { parts.append("**[\(h.uppercased())]**") }
            // Two trailing spaces keep each sung line on its own line in Markdown.
            for line in b.lines {
                let r = rows(line, o)
                parts.append(prefix(line, o) + r[0] + "  ")
                parts += r.dropFirst().map { "*\($0)*  " }
            }
            return parts.joined(separator: "\n")
        }.joined(separator: "\n\n")
        return out + "\n"
    }

    static func richText(_ project: SongProject, _ o: ExportOptions, type: NSAttributedString.DocumentType) throws -> Data {
        let body = NSFont.systemFont(ofSize: o.fontSize)
        let head = NSFont.boldSystemFont(ofSize: o.fontSize * 0.7)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = o.fontSize * 0.25
        let doc = NSMutableAttributedString()
        let rtlPara = para.mutableCopy() as! NSMutableParagraphStyle
        rtlPara.baseWritingDirection = .rightToLeft
        rtlPara.alignment = .right
        func add(_ s: String, _ font: NSFont, _ color: NSColor = .textColor) {
            // Right-to-left scripts (Arabic, Hebrew…) get a right-to-left paragraph so they read and align correctly.
            let style = TextDirection.isRightToLeft(s) ? rtlPara : para
            doc.append(NSAttributedString(string: s, attributes: [.font: font, .paragraphStyle: style, .foregroundColor: color]))
        }
        let second = NSFont.systemFont(ofSize: o.fontSize * 0.75)
        for (i, b) in blocks(project, o).enumerated() {
            if i > 0 { add("\n", body) }
            if let h = b.heading { add("[\(h.uppercased())]\n", head, .secondaryLabelColor) }
            for line in b.lines {
                let r = rows(line, o)
                add(prefix(line, o) + r[0] + "\n", body)
                for extra in r.dropFirst() { add(extra + "\n", second, .secondaryLabelColor) }
            }
        }
        let attrs: [NSAttributedString.DocumentAttributeKey: Any] = [.documentType: type, .title: project.title]
        return try doc.data(from: NSRange(location: 0, length: doc.length), documentAttributes: attrs)
    }

    // MARK: Timed formats

    /// Sung lines with tidy times: each ends before the next starts and lasts at least a moment.
    static func cues(_ project: SongProject, _ o: ExportOptions) -> [SongLine] {
        var lines = project.sungLines.filter { !(o.skipUnheardLines && $0.isUnheard) }
        lines.sort { $0.start < $1.start }
        for i in lines.indices {
            let nextStart = i + 1 < lines.count ? lines[i + 1].start : max(project.duration, lines[i].end + 2)
            // Hold a line on screen a little past its last word, but never over the next one.
            lines[i].end = min(max(lines[i].end + 0.4, lines[i].start + 1.0), nextStart)
            if lines[i].end <= lines[i].start { lines[i].end = lines[i].start + 0.01 }
        }
        return lines
    }

    static func stamp(_ t: Double, separator: Character) -> String {
        let ms = Int((max(t, 0) * 1000).rounded())
        return String(format: "%02d:%02d:%02d%@%03d", ms / 3_600_000, (ms / 60_000) % 60, (ms / 1000) % 60, String(separator), ms % 1000)
    }

    public static func srt(_ project: SongProject, _ o: ExportOptions) -> String {
        cues(project, o).enumerated().map { i, l in
            "\(i + 1)\n\(stamp(l.start, separator: ",")) --> \(stamp(l.end, separator: ","))\n\(rows(l, o).joined(separator: "\n"))\n"
        }.joined(separator: "\n")
    }

    public static func vtt(_ project: SongProject, _ o: ExportOptions) -> String {
        "WEBVTT\n\n" + cues(project, o).map { l in
            "\(stamp(l.start, separator: ".")) --> \(stamp(l.end, separator: "."))\n\(rows(l, o).joined(separator: "\n"))\n"
        }.joined(separator: "\n")
    }

    static func lrcStamp(_ t: Double) -> String {
        let cs = Int((max(t, 0) * 100).rounded())
        return String(format: "%02d:%02d.%02d", cs / 6000, (cs / 100) % 60, cs % 100)
    }

    public static func lrc(_ project: SongProject, _ o: ExportOptions) -> String {
        var out = "[ti:\(project.title)]\n"
        if project.duration > 0 { out += "[length:\(shortClock(project.duration))]\n" }
        out += "[re:CarryMEok]\n"
        let cues = cues(project, o)
        for (i, line) in cues.enumerated() {
            let r = rows(line, o)
            if o.lrcWordTimes, !line.words.isEmpty, showsOriginal(line, o) {
                out += "[\(lrcStamp(line.start))]" + line.words.map { "<\(lrcStamp($0.start))>\($0.text)" }.joined(separator: " ")
                out += " <\(lrcStamp(line.words.last!.end))>\n"
            } else {
                out += "[\(lrcStamp(line.start))]\(r[0])\n"
            }
            // A second line repeats the timestamp, the usual way LRC players carry translations.
            for extra in r.dropFirst() { out += "[\(lrcStamp(line.start))]\(extra)\n" }
            // Blank the display during long gaps so old lines don't linger.
            let next = i + 1 < cues.count ? cues[i + 1].start : nil
            if let next, next - line.end > 4 { out += "[\(lrcStamp(line.end))]\n" }
        }
        return out
    }

    // MARK: Project

    public static func projectJSON(_ project: SongProject) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(project)
    }

    public static func loadProject(_ data: Data) throws -> SongProject {
        try JSONDecoder().decode(SongProject.self, from: data)
    }
}
