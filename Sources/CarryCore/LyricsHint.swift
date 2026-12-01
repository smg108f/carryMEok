import Foundation

/// Lyrics typed or loaded by the user, used to steer transcription.
///
/// Accepts plain text or Markdown. Understands:
/// - an optional front-matter block between `---` lines (`key: value`), e.g. `media-language: en-US`
/// - section markers on their own line, e.g. `[intro]`, `[chorus]`, `[verse 2]`
/// - blank lines as verse breaks
/// - Markdown headings (`# Title`) are treated as section markers
public struct LyricsHint: Sendable {
    public var metadata: [String: String]
    public var entries: [Entry]

    public enum Entry: Sendable, Equatable {
        case section(String)
        case line(text: String, stanzaBreakBefore: Bool)
    }

    public init(parsing raw: String) {
        var lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        metadata = [:]

        // Front matter: first non-empty line is `---`, read until the next `---`.
        if let first = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
           lines[first].trimmingCharacters(in: .whitespaces) == "---",
           let close = lines[(first + 1)...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            for line in lines[(first + 1)..<close] {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") { value = String(value.dropFirst().dropLast()) }
                metadata[key] = value
            }
            lines = Array(lines[(close + 1)...])
        }

        entries = []
        var pendingBreak = false
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { pendingBreak = true; continue }
            if let name = Self.sectionName(line) {
                entries.append(.section(name))
                pendingBreak = true
                continue
            }
            let hasPrevLine = entries.contains { if case .line = $0 { true } else { false } }
            entries.append(.line(text: Self.stripMarkdown(line), stanzaBreakBefore: pendingBreak && hasPrevLine))
            pendingBreak = false
        }
    }

    /// The language tag from the front matter, if any (`media-language`, `language`, or `lang`).
    public var languageTag: String? { metadata["media-language"] ?? metadata["language"] ?? metadata["lang"] }

    public var isEmpty: Bool { !entries.contains { if case .line = $0 { true } else { false } } }

    /// Every word of the lyrics, for steering the recognizer.
    public var vocabulary: [String] {
        var seen = Set<String>(), out: [String] = []
        for case let .line(text, _) in entries {
            for w in Tokenizer.displayWords(text) {
                let n = Tokenizer.normalize(w)
                if n.count > 2, seen.insert(n).inserted { out.append(w.trimmingCharacters(in: .punctuationCharacters)) }
            }
        }
        return out
    }

    /// The lyric lines as one paragraph, for priming Whisper's decoder.
    public var promptText: String {
        entries.compactMap { if case let .line(text, _) = $0 { text } else { nil } }.joined(separator: " ")
    }

    static func sectionName(_ line: String) -> String? {
        if line.hasPrefix("["), line.hasSuffix("]"), line.count > 2 {
            return String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        if line.hasPrefix("#") {
            let name = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name
        }
        return nil
    }

    static func stripMarkdown(_ line: String) -> String {
        var s = line
        for marker in ["**", "__", "*", "_", "`"] where s.hasPrefix(marker) && s.hasSuffix(marker) && s.count > marker.count * 2 {
            s = String(s.dropFirst(marker.count).dropLast(marker.count))
        }
        if s.hasPrefix("> ") { s.removeFirst(2) }
        return s
    }
}

public enum Tokenizer {
    /// Words as written, punctuation kept, split on whitespace.
    public static func displayWords(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            .filter { !normalize($0).isEmpty }
    }

    /// Lowercased letters and digits only, for comparing sung words with lyric words.
    public static func normalize(_ word: String) -> String {
        let folded = word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }
}
