import Foundation

/// A word with a time range in seconds, measured from the start of the audio file.
public struct TimedWord: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var start: Double
    public var end: Double
    /// How the time was found: heard by the recognizer, or guessed from its neighbours.
    public var timing: Timing
    public var confidence: Double?

    public enum Timing: String, Codable, Sendable {
        /// The recognizer heard this word (or a close match) at this time.
        case heard
        /// The recognizer heard *something* here, but not a close match to the lyric word.
        case approximate
        /// No recognized word lined up; the time was spread out from the words around it.
        case estimated
    }

    public init(text: String, start: Double, end: Double, timing: Timing = .heard, confidence: Double? = nil) {
        self.text = text
        self.start = start
        self.end = end
        self.timing = timing
        self.confidence = confidence
    }
}

/// One row of the song: a sung line, or a section marker such as `[chorus]`.
public struct SongLine: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var kind: Kind
    public var text: String
    public var start: Double
    public var end: Double
    public var words: [TimedWord]
    /// True when a blank line came before this line in the lyrics (a new verse).
    public var stanzaBreakBefore: Bool
    /// The section this line belongs to, e.g. "intro", if the lyrics had markers.
    public var section: String?
    /// An optional second line shown with this one: a transliteration (e.g. Latin letters for
    /// Arabic or Japanese) or a translation. Nil when there is none.
    public var secondary: String?

    public enum Kind: String, Codable, Sendable {
        /// A line from the lyrics hint (or from the transcript when there was no hint).
        case lyric
        /// Words that were sung but are not in the lyrics hint.
        case extra
        /// A section marker like `[intro]`. Not shown in subtitles, shown in prompter scripts.
        case section
    }

    public init(kind: Kind = .lyric, text: String, start: Double = 0, end: Double = 0,
                words: [TimedWord] = [], stanzaBreakBefore: Bool = false, section: String? = nil) {
        self.kind = kind
        self.text = text
        self.start = start
        self.end = end
        self.words = words
        self.stanzaBreakBefore = stanzaBreakBefore
        self.section = section
    }

    /// Share of the line's words that the recognizer actually heard, 0...1.
    public var heardRatio: Double {
        guard !words.isEmpty else { return kind == .section ? 1 : 0 }
        let heard = words.filter { $0.timing == .heard }.count
        return Double(heard) / Double(words.count)
    }

    /// True when none of the line's words were heard, so its timing is a guess.
    public var isUnheard: Bool { kind != .section && !words.isEmpty && words.allSatisfy { $0.timing == .estimated } }

    /// Replace the text and keep the line's start and end, re-timing words to fit.
    public mutating func setText(_ newText: String) {
        text = newText
        guard kind != .section else { return }
        let tokens = Tokenizer.displayWords(newText)
        if tokens.count == words.count {
            for i in words.indices { words[i].text = tokens[i] }
            return
        }
        words = Self.spread(tokens, from: start, to: end)
    }

    /// Move the whole line, words included, to a new start time.
    public mutating func shift(by delta: Double) {
        start += delta
        end += delta
        for i in words.indices {
            words[i].start += delta
            words[i].end += delta
        }
    }

    /// Change the start or end and stretch the word timings to match.
    public mutating func retime(start newStart: Double, end newEnd: Double) {
        let oldStart = start, oldLen = max(end - start, 0.001)
        let newLen = max(newEnd - newStart, 0.001)
        start = newStart
        end = max(newEnd, newStart)
        for i in words.indices {
            words[i].start = newStart + (words[i].start - oldStart) / oldLen * newLen
            words[i].end = newStart + (words[i].end - oldStart) / oldLen * newLen
        }
    }

    /// Lay words out evenly by character count between two times.
    static func spread(_ tokens: [String], from start: Double, to end: Double,
                       timing: TimedWord.Timing = .estimated) -> [TimedWord] {
        guard !tokens.isEmpty else { return [] }
        let weights = tokens.map { Double(max(Tokenizer.normalize($0).count, 1)) + 1 }
        let total = weights.reduce(0, +)
        var t = start
        let span = max(end - start, 0)
        return zip(tokens, weights).map { token, w in
            let d = span * w / total
            defer { t += d }
            return TimedWord(text: token, start: t, end: t + d, timing: timing)
        }
    }
}

/// Everything the app saves: which audio, the lyrics hint, and the timed lines.
public struct SongProject: Codable, Sendable {
    public var formatVersion = 1
    public var title: String
    /// Path to the audio. Relative to the project file when saved next to it.
    public var audioPath: String?
    /// Optional instrumental/backing track played along with the vocals. Same path rules as `audioPath`.
    public var backingPath: String?
    public var localeIdentifier: String
    /// The recognizer used. Nil in projects saved before engines were selectable (those used Apple).
    public var engine: Engine?
    /// The Whisper model variant, when `engine` is `.whisper`.
    public var whisperModel: String?
    public var lyricsHint: String
    /// The second lyrics text (transliteration or translation) the second lines came from, if any.
    public var secondLyrics: String?
    public var lines: [SongLine]
    /// What the recognizer heard, untouched, so alignment can be re-run after editing the hint.
    public var recognized: [TimedWord]
    public var duration: Double

    public init(title: String, audioPath: String? = nil, localeIdentifier: String = "en-US",
                lyricsHint: String = "", lines: [SongLine] = [], recognized: [TimedWord] = [], duration: Double = 0) {
        self.title = title
        self.audioPath = audioPath
        self.localeIdentifier = localeIdentifier
        self.lyricsHint = lyricsHint
        self.lines = lines
        self.recognized = recognized
        self.duration = duration
    }

    /// The sung lines only (no section markers), in time order.
    public var sungLines: [SongLine] { lines.filter { $0.kind != .section } }
}

public enum TimeFormat {
    /// `m:ss.cc`, e.g. `1:05.32`.
    public static func clock(_ seconds: Double) -> String {
        let cs = Int((max(seconds, 0) * 100).rounded())
        return String(format: "%d:%02d.%02d", cs / 6000, (cs / 100) % 60, cs % 100)
    }

    /// Parse `m:ss.cc`, `h:mm:ss.cc`, or plain seconds.
    public static func parse(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").map(String.init)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var total = 0.0
        for p in parts {
            guard let v = Double(p), v >= 0 else { return nil }
            total = total * 60 + v
        }
        return total
    }
}

extension SongProject {
    /// A copy whose audio path is relative to `directory` when the audio lives under it,
    /// so a project folder can be moved or shared without exposing full paths.
    public func relativized(to directory: URL) -> SongProject {
        var copy = self
        let base = directory.standardizedFileURL.path
        let prefix = base.hasSuffix("/") ? base : base + "/"
        func rel(_ path: String?) -> String? {
            guard let path, path.hasPrefix("/") else { return path }
            let full = URL(fileURLWithPath: path).standardizedFileURL.path
            return full.hasPrefix(prefix) ? String(full.dropFirst(prefix.count)) : path
        }
        copy.audioPath = rel(audioPath)
        copy.backingPath = rel(backingPath)
        return copy
    }

    /// The audio file, resolving a relative path against the project file's folder.
    public func audioURL(relativeTo directory: URL?) -> URL? { Self.resolve(audioPath, directory) }

    /// The backing track, resolving a relative path against the project file's folder.
    public func backingURL(relativeTo directory: URL?) -> URL? { Self.resolve(backingPath, directory) }

    static func resolve(_ path: String?, _ directory: URL?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        return directory.map { $0.appendingPathComponent(path) }
    }
}
