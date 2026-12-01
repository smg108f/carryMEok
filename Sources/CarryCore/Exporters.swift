import AppKit
import Foundation

public enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case prompterText, prompterRTF, prompterWord, markdown, srt, vtt, lrc, project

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
    public init() {}
}

public enum Exporter {
    public static func data(for project: SongProject, format: ExportFormat, options: ExportOptions = .init()) throws -> Data {
        switch format {
        case .prompterText: return Data(prompterText(project, options).utf8)
        case .markdown: return Data(markdown(project, options).utf8)
        case .prompterRTF: return try richText(project, options, type: .rtf)
        case .prompterWord: return try richText(project, options, type: .officeOpenXML)
        case .srt: return Data(srt(project, options).utf8)
        case .vtt: return Data(vtt(project, options).utf8)
        case .lrc: return Data(lrc(project, options).utf8)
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
            out += b.lines.map { prefix($0, o) + $0.text }
            return out.joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }

    public static func markdown(_ project: SongProject, _ o: ExportOptions) -> String {
        var out = "# \(project.title)\n\n"
        out += blocks(project, o).map { b in
            var parts: [String] = []
            if let h = b.heading { parts.append("**[\(h.uppercased())]**") }
            // Two trailing spaces keep each sung line on its own line in Markdown.
            parts += b.lines.map { prefix($0, o) + $0.text + "  " }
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
        func add(_ s: String, _ font: NSFont, _ color: NSColor = .textColor) {
            doc.append(NSAttributedString(string: s, attributes: [.font: font, .paragraphStyle: para, .foregroundColor: color]))
        }
        for (i, b) in blocks(project, o).enumerated() {
            if i > 0 { add("\n", body) }
            if let h = b.heading { add("[\(h.uppercased())]\n", head, .secondaryLabelColor) }
            for line in b.lines { add(prefix(line, o) + line.text + "\n", body) }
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
            "\(i + 1)\n\(stamp(l.start, separator: ",")) --> \(stamp(l.end, separator: ","))\n\(l.text)\n"
        }.joined(separator: "\n")
    }

    public static func vtt(_ project: SongProject, _ o: ExportOptions) -> String {
        "WEBVTT\n\n" + cues(project, o).map { l in
            "\(stamp(l.start, separator: ".")) --> \(stamp(l.end, separator: "."))\n\(l.text)\n"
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
            if o.lrcWordTimes, !line.words.isEmpty {
                out += "[\(lrcStamp(line.start))]" + line.words.map { "<\(lrcStamp($0.start))>\($0.text)" }.joined(separator: " ")
                out += " <\(lrcStamp(line.words.last!.end))>\n"
            } else {
                out += "[\(lrcStamp(line.start))]\(line.text)\n"
            }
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
