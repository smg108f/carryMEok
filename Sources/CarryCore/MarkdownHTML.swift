import Foundation

/// Turns the tutorials' Markdown into HTML for the in-app Help window. Covers what the tutorials use:
/// headings, paragraphs, bulleted and numbered lists, block quotes, simple pipe tables, images,
/// links, bold, italic and inline code. HTML comments (the drafting notes) are left out.
public enum MarkdownHTML {
    public static func render(_ markdown: String) -> String {
        let source = removingComments(markdown)
        var html: [String] = []
        var paragraph: [String] = []
        var list: (ordered: Bool, items: [String])?
        var quote: [String] = []
        var table: [String] = []

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let text = paragraph.joined(separator: " ")
            // An image on its own is a figure, not a paragraph.
            if paragraph.count == 1, text.hasPrefix("!["), text.hasSuffix(")") {
                html.append("<figure>\(inline(text))</figure>")
            } else {
                html.append("<p>\(inline(text))</p>")
            }
            paragraph = []
        }
        func flushList() {
            guard let l = list else { return }
            let tag = l.ordered ? "ol" : "ul"
            html.append("<\(tag)>" + l.items.map { "<li>\(inline($0))</li>" }.joined() + "</\(tag)>")
            list = nil
        }
        func flushQuote() {
            guard !quote.isEmpty else { return }
            html.append("<blockquote><p>\(inline(quote.joined(separator: " ")))</p></blockquote>")
            quote = []
        }
        func flushTable() {
            guard !table.isEmpty else { return }
            let rows = table.map(cells).filter { !$0.allSatisfy { $0.allSatisfy { "-: ".contains($0) } } }
            var out = "<table>"
            for (i, row) in rows.enumerated() {
                let tag = i == 0 ? "th" : "td"
                out += "<tr>" + row.map { "<\(tag)>\(inline($0))</\(tag)>" }.joined() + "</tr>"
            }
            html.append(out + "</table>")
            table = []
        }
        func flushAll() { flushParagraph(); flushList(); flushQuote(); flushTable() }

        for raw in source.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flushAll(); continue }
            if let level = headingLevel(line) {
                flushAll()
                let text = line.dropFirst(level).trimmingCharacters(in: .whitespaces)
                html.append("<h\(level) id=\"\(slug(text))\">\(inline(text))</h\(level)>")
            } else if line.hasPrefix(">") {
                flushParagraph(); flushList(); flushTable()
                quote.append(line.dropFirst().trimmingCharacters(in: .whitespaces))
            } else if line.hasPrefix("|") {
                flushParagraph(); flushList(); flushQuote()
                table.append(line)
            } else if let item = listItem(line) {
                flushParagraph(); flushQuote(); flushTable()
                if list == nil || list!.ordered != item.ordered { flushList(); list = (item.ordered, []) }
                list!.items.append(item.text)
            } else if list != nil, raw.hasPrefix("   ") || raw.hasPrefix("  ") {
                // A wrapped continuation of the last list item.
                list!.items[list!.items.count - 1] += " " + line
            } else {
                flushList(); flushQuote(); flushTable()
                paragraph.append(line)
            }
        }
        flushAll()
        return html.joined(separator: "\n")
    }

    static func removingComments(_ s: String) -> String {
        var out = s
        while let start = out.range(of: "<!--") {
            guard let end = out.range(of: "-->", range: start.upperBound..<out.endIndex) else {
                out.removeSubrange(start.lowerBound..<out.endIndex)
                break
            }
            out.removeSubrange(start.lowerBound..<end.upperBound)
        }
        return out
    }

    static func headingLevel(_ line: String) -> Int? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return hashes
    }

    static func listItem(_ line: String) -> (ordered: Bool, text: String)? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") { return (false, String(line.dropFirst(2))) }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(". ") {
            return (true, String(line.dropFirst(digits.count + 2)))
        }
        return nil
    }

    static func cells(_ row: String) -> [String] {
        var t = row.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// `Much Ado!` → `much-ado`.
    public static func slug(_ s: String) -> String {
        let kept = s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(kept).split(separator: " ").joined(separator: "-")
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Inline markup: code first (its contents stay literal), then images, links, bold, italic.
    static func inline(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while let tick = rest.firstIndex(of: "`") {
            out += spans(String(rest[..<tick]))
            let after = rest.index(after: tick)
            guard let close = rest[after...].firstIndex(of: "`") else { out += spans(String(rest[tick...])); rest = ""; break }
            out += "<code>\(escape(String(rest[after..<close])))</code>"
            rest = rest[rest.index(after: close)...]
        }
        return out + spans(String(rest))
    }

    static func spans(_ text: String) -> String {
        var s = escape(text)
        func replace(_ pattern: String, _ template: String) {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return }
            s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
        }
        replace(#"!\[([^\]]*)\]\(([^)\s]+)\)"#, #"<img src="$2" alt="$1">"#)
        replace(#"\[([^\]]+)\]\(([^)\s]+)\)"#, #"<a href="$2">$1</a>"#)
        replace(#"\*\*([^*]+)\*\*"#, "<strong>$1</strong>")
        replace(#"(?<![\w*])\*([^*\s][^*]*)\*(?![\w*])"#, "<em>$1</em>")
        return s
    }
}
