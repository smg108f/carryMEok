import Foundation

/// Lines up the words the recognizer heard with the words of the lyrics hint, so every lyric
/// line gets a start and end time even when the recognizer misheard some of it.
///
/// It is a Needleman–Wunsch style global alignment over words, with fuzzy word matching and
/// two extra moves so "quick sands" can match "quicksands" (and the reverse).
public enum Aligner {
    public struct Options: Sendable {
        /// Runs of this many sung words that are not in the lyrics become their own `extra` line.
        public var minExtraRun = 3
        /// Longest time given to a word whose timing has to be estimated.
        public var maxEstimatedWord = 0.6
        public init() {}
    }

    /// A summary of how well the hint matched what was sung.
    public struct Report: Sendable, CustomStringConvertible {
        public var lyricWords = 0
        public var heard = 0
        public var approximate = 0
        public var estimated = 0
        public var extraLines = 0
        public var unheardLines = 0
        public var description: String {
            let pct = lyricWords == 0 ? 0 : Int((Double(heard) / Double(lyricWords) * 100).rounded())
            return "\(heard)/\(lyricWords) lyric words heard (\(pct)%), \(approximate) approximate, \(estimated) estimated; \(unheardLines) unheard lines, \(extraLines) extra lines"
        }
    }

    // MARK: - With a lyrics hint

    public static func align(hint: LyricsHint, recognized: [TimedWord], duration: Double,
                             options: Options = .init()) -> (lines: [SongLine], report: Report) {
        // 1. Build lyric lines and a flat list of lyric tokens pointing back at them.
        var lines: [SongLine] = []
        var section: String?
        struct Token { var line: Int; var word: Int; var norm: String }
        var tokens: [Token] = []
        for entry in hint.entries {
            switch entry {
            case .section(let name):
                section = name
                lines.append(SongLine(kind: .section, text: name, section: name))
            case let .line(text, brk):
                let words = Tokenizer.displayWords(text).map { TimedWord(text: $0, start: 0, end: 0, timing: .estimated) }
                let li = lines.count
                for wi in words.indices { tokens.append(Token(line: li, word: wi, norm: Tokenizer.normalize(words[wi].text))) }
                lines.append(SongLine(kind: .lyric, text: text, words: words, stanzaBreakBefore: brk, section: section))
            }
        }

        let rec = recognized.filter { !Tokenizer.normalize($0.text).isEmpty }
        let recNorm = rec.map { Tokenizer.normalize($0.text) }
        // Sung words that aren't in the lyrics are cheaper to skip between lines than inside one,
        // so extra phrases land between lyric lines instead of stretching a line.
        let boundary = (0...tokens.count).map { i in i == 0 || i == tokens.count || tokens[i - 1].line != tokens[i].line }
        let ops = alignOps(tokens.map(\.norm), recNorm, boundary: boundary)

        // 2. Give each lyric token the time of what it lined up with.
        var tokenTime = [(Double, Double, TimedWord.Timing, Double?)?](repeating: nil, count: tokens.count)
        var extraRuns: [(afterToken: Int, words: [TimedWord])] = []
        var currentRun: [TimedWord] = []
        var lastToken = -1
        func flushRun() {
            if currentRun.count >= options.minExtraRun { extraRuns.append((lastToken, currentRun)) }
            currentRun = []
        }
        for op in ops {
            switch op {
            case let .pair(li, lc, ri, rc, sim):
                flushRun()
                let s = rec[ri].start, e = rec[ri + rc - 1].end
                let timing: TimedWord.Timing = sim >= matchThreshold ? .heard : .approximate
                let conf = rec[ri].confidence
                // Split the time across the lyric tokens by length.
                let lens = (0..<lc).map { Double(max(tokens[li + $0].norm.count, 1)) }
                let total = lens.reduce(0, +)
                var t = s
                for k in 0..<lc {
                    let d = (e - s) * lens[k] / total
                    tokenTime[li + k] = (t, t + d, timing, conf)
                    t += d
                }
                lastToken = li + lc - 1
            case .skipLyric(let li):
                flushRun()
                lastToken = li
            case .skipHeard(let ri):
                currentRun.append(rec[ri])
            }
        }
        flushRun()

        // 2b. A line where only one word lined up, with nothing heard in the lines around it, is
        // usually a coincidence (common words like "play" or "with"). Drop those weak anchors so
        // they don't drag a line far from where it belongs.
        var heardPerLine = [Int: Int](), wordsPerLine = [Int: Int](), tokensOfLine = [Int: [Int]]()
        for (k, tok) in tokens.enumerated() {
            wordsPerLine[tok.line, default: 0] += 1
            tokensOfLine[tok.line, default: []].append(k)
            if tokenTime[k]?.2 == .heard { heardPerLine[tok.line, default: 0] += 1 }
        }
        let lyricLineIdx = lines.indices.filter { lines[$0].kind == .lyric && !lines[$0].words.isEmpty }
        for (n, li) in lyricLineIdx.enumerated() where (wordsPerLine[li] ?? 0) >= 3 && (heardPerLine[li] ?? 0) <= 1 {
            let prevQuiet = n == 0 || (heardPerLine[lyricLineIdx[n - 1]] ?? 0) == 0
            let nextQuiet = n + 1 == lyricLineIdx.count || (heardPerLine[lyricLineIdx[n + 1]] ?? 0) == 0
            if prevQuiet && nextQuiet { for k in tokensOfLine[li] ?? [] { tokenTime[k] = nil } }
        }

        // 3. Fill in tokens nobody heard, from their neighbours.
        fillEstimates(&tokenTime, lineOf: tokens.map(\.line), duration: duration, maxWord: options.maxEstimatedWord)

        var report = Report(lyricWords: tokens.count)
        for (k, tok) in tokens.enumerated() {
            guard let (s, e, timing, conf) = tokenTime[k] else { continue }
            lines[tok.line].words[tok.word].start = s
            lines[tok.line].words[tok.word].end = e
            lines[tok.line].words[tok.word].timing = timing
            lines[tok.line].words[tok.word].confidence = conf
            switch timing {
            case .heard: report.heard += 1
            case .approximate: report.approximate += 1
            case .estimated: report.estimated += 1
            }
        }
        for i in lines.indices where lines[i].kind == .lyric {
            if let f = lines[i].words.first, let l = lines[i].words.last { lines[i].start = f.start; lines[i].end = l.end }
            if lines[i].isUnheard { report.unheardLines += 1 }
        }

        // 4. Insert sung phrases that are not in the hint as `extra` lines.
        var insertAfterLine: [Int: [SongLine]] = [:]
        for run in extraRuns {
            let afterLine = run.afterToken >= 0 ? tokens[run.afterToken].line : -1
            let text = run.words.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            let words = run.words.map { var w = $0; w.text = w.text.trimmingCharacters(in: .whitespaces); w.timing = .heard; return w }
            let sec = afterLine >= 0 ? lines[afterLine].section : nil
            insertAfterLine[afterLine, default: []].append(
                SongLine(kind: .extra, text: text, start: words.first!.start, end: words.last!.end, words: words, section: sec))
            report.extraLines += 1
        }
        var merged: [SongLine] = insertAfterLine[-1] ?? []
        for (i, line) in lines.enumerated() {
            merged.append(line)
            merged.append(contentsOf: insertAfterLine[i] ?? [])
        }

        finishSections(&merged, duration: duration)
        return (merged, report)
    }

    // MARK: - Without a hint

    /// Turn raw recognized words into subtitle-sized lines: break at sentence ends,
    /// at pauses, or when a line gets long.
    public static func linesFromTranscript(_ recognized: [TimedWord], pause: Double = 0.6,
                                           verseBreak: Double = 2.5, maxWords: Int = 9) -> [SongLine] {
        var lines: [SongLine] = []
        var current: [TimedWord] = []
        var breakBeforeCurrent = false
        func flush() {
            guard !current.isEmpty else { return }
            let words = current.map { var w = $0; w.text = w.text.trimmingCharacters(in: .whitespaces); return w }
            lines.append(SongLine(kind: .lyric, text: words.map(\.text).joined(separator: " "),
                                  start: words.first!.start, end: words.last!.end, words: words,
                                  stanzaBreakBefore: breakBeforeCurrent))
            current = []
            breakBeforeCurrent = false
        }
        var lastEnd: Double?
        for w in recognized where !Tokenizer.normalize(w.text).isEmpty {
            if let lastEnd {
                let gap = w.start - lastEnd
                if gap >= pause || current.count >= maxWords { flush() }
                if gap >= verseBreak, current.isEmpty, !lines.isEmpty { breakBeforeCurrent = true }
            }
            current.append(w)
            lastEnd = w.end
            if let c = w.text.trimmingCharacters(in: .whitespaces).last, ".?!".contains(c) { flush() }
        }
        flush()
        return lines
    }

    // MARK: - Internals

    static let matchThreshold = 0.6

    enum Op: Equatable {
        /// `lc` lyric tokens from `li` paired with `rc` recognized words from `ri`.
        case pair(li: Int, lc: Int, ri: Int, rc: Int, sim: Double)
        case skipLyric(Int)
        case skipHeard(Int)
    }

    static let gapLyric = -0.7
    static let gapHeard = -0.6

    static func pairScore(_ sim: Double) -> Double {
        sim >= matchThreshold ? 1 + 2 * sim : sim - 1
    }

    static func alignOps(_ lyric: [String], _ heard: [String], boundary: [Bool]? = nil) -> [Op] {
        let n = lyric.count, m = heard.count
        let w = m + 1
        var score = [Double](repeating: -.infinity, count: (n + 1) * w)
        var move = [UInt8](repeating: 0, count: (n + 1) * w) // 1 diag, 2 up(skip lyric), 3 left(skip heard), 4 2:1, 5 1:2
        var sims = [Double](repeating: 0, count: (n + 1) * w)
        score[0] = 0
        for i in 1...max(n, 1) where i <= n { score[i * w] = Double(i) * gapLyric; move[i * w] = 2 }
        for j in 1...max(m, 1) where j <= m { score[j] = Double(j) * gapHeard * 0.7; move[j] = 3 }
        guard n > 0, m > 0 else { return backtrack(n, m, w, move, sims) }
        for i in 1...n {
            for j in 1...m {
                let k = i * w + j
                let s1 = similarity(lyric[i - 1], heard[j - 1])
                var best = score[k - w - 1] + pairScore(s1), mv: UInt8 = 1, bs = s1
                let up = score[k - w] + gapLyric
                if up > best { best = up; mv = 2 }
                let left = score[k - 1] + (boundary?[i] == true ? gapHeard * 0.7 : gapHeard)
                if left > best { best = left; mv = 3 }
                if i >= 2 {
                    let s = similarity(lyric[i - 2] + lyric[i - 1], heard[j - 1])
                    if s >= matchThreshold {
                        let v = score[k - 2 * w - 1] + pairScore(s) + 0.5
                        if v > best { best = v; mv = 4; bs = s }
                    }
                }
                if j >= 2 {
                    let s = similarity(lyric[i - 1], heard[j - 2] + heard[j - 1])
                    if s >= matchThreshold {
                        let v = score[k - w - 2] + pairScore(s) + 0.5
                        if v > best { best = v; mv = 5; bs = s }
                    }
                }
                score[k] = best; move[k] = mv; sims[k] = bs
            }
        }
        return backtrack(n, m, w, move, sims)
    }

    private static func backtrack(_ n: Int, _ m: Int, _ w: Int, _ move: [UInt8], _ sims: [Double]) -> [Op] {
        var ops: [Op] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            let k = i * w + j
            switch move[k] {
            case 1: ops.append(.pair(li: i - 1, lc: 1, ri: j - 1, rc: 1, sim: sims[k])); i -= 1; j -= 1
            case 2: ops.append(.skipLyric(i - 1)); i -= 1
            case 3: ops.append(.skipHeard(j - 1)); j -= 1
            case 4: ops.append(.pair(li: i - 2, lc: 2, ri: j - 1, rc: 1, sim: sims[k])); i -= 2; j -= 1
            case 5: ops.append(.pair(li: i - 1, lc: 1, ri: j - 2, rc: 2, sim: sims[k])); i -= 1; j -= 2
            default: if i > 0 { ops.append(.skipLyric(i - 1)); i -= 1 } else { ops.append(.skipHeard(j - 1)); j -= 1 }
            }
        }
        return ops.reversed()
    }

    /// 1 for identical words, 0 for nothing in common (normalized Levenshtein).
    static func similarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1 }
        let x = Array(a), y = Array(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var prev = Array(0...y.count), cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            cur[0] = i
            for j in 1...y.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return 1 - Double(prev[y.count]) / Double(max(x.count, y.count))
    }

    /// Give tokens with no time a guess. Words in the same line as a timed neighbour hug that
    /// neighbour; whole lines nobody heard are spread across the gap.
    static func fillEstimates(_ times: inout [(Double, Double, TimedWord.Timing, Double?)?], lineOf: [Int],
                              duration: Double, maxWord: Double) {
        var k = 0
        while k < times.count {
            guard times[k] == nil else { k += 1; continue }
            var end = k
            while end < times.count, times[end] == nil { end += 1 }
            let gapStart = k > 0 ? times[k - 1]!.1 : 0
            let gapEnd = end < times.count ? times[end]!.0 : max(duration, gapStart)
            let prevLine = k > 0 ? lineOf[k - 1] : nil
            let nextLine = end < times.count ? lineOf[end] : nil

            // Split the run into: tail of previous line, whole middle lines, head of next line.
            var head: [Int] = [], tail: [Int] = [], middle: [[Int]] = []
            for t in k..<end {
                if lineOf[t] == prevLine { head.append(t) }
                else if lineOf[t] == nextLine { tail.append(t) }
                else if let last = middle.last, lineOf[last[0]] == lineOf[t] { middle[middle.count - 1].append(t) }
                else { middle.append([t]) }
            }
            let span = max(gapEnd - gapStart, 0)
            let wordDur = min(maxWord, span / Double(max(end - k, 1)))
            var t = gapStart
            for idx in head { times[idx] = (t, t + wordDur, .estimated, nil); t += wordDur }
            var u = gapEnd - Double(tail.count) * wordDur
            for idx in tail { times[idx] = (u, u + wordDur, .estimated, nil); u += wordDur }
            if !middle.isEmpty {
                let lo = gapStart + Double(head.count) * wordDur
                let hi = gapEnd - Double(tail.count) * wordDur
                let slot = max(hi - lo, 0) / Double(middle.count)
                for (mi, group) in middle.enumerated() {
                    let d = min(wordDur, slot / Double(group.count))
                    var s = lo + Double(mi) * slot
                    for idx in group { times[idx] = (s, s + d, .estimated, nil); s += d }
                }
            }
            k = end
        }
    }

    /// Section markers take the start time of the first line after them.
    static func finishSections(_ lines: inout [SongLine], duration: Double) {
        var nextStart = duration
        for i in lines.indices.reversed() {
            if lines[i].kind == .section {
                lines[i].start = nextStart; lines[i].end = nextStart
            } else {
                nextStart = lines[i].start
            }
        }
    }
}
