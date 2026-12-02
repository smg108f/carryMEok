import AVFoundation
import Foundation
import Speech

/// On-device speech recognition with Apple's SpeechAnalyzer (macOS 26+).
///
/// Audio never leaves the Mac. The first run for a language may download Apple's speech model
/// for that language through the system (the same way Dictation does); after that it works offline.
public enum Transcriber {
    public enum Failure: LocalizedError {
        case unsupportedLanguage(String)
        case unavailable

        public var errorDescription: String? {
            switch self {
            case .unsupportedLanguage(let tag): "On-device transcription does not support the language “\(tag)” on this Mac."
            case .unavailable: "On-device transcription is not available on this Mac."
            }
        }
    }

    public enum Progress: Sendable {
        case preparingModel
        case downloadingModel(Double)
        case transcribing(Double)
    }

    /// Transcribe an audio file and return every recognized word with its time.
    ///
    /// - Parameters:
    ///   - vocabulary: words to nudge the recognizer toward, e.g. the words of the lyrics.
    ///   - progress: called from a background task as work proceeds.
    public static func transcribe(fileAt url: URL, locale requested: Locale, vocabulary: [String] = [],
                                  progress: (@Sendable (Progress) -> Void)? = nil) async throws -> (words: [TimedWord], duration: Double) {
        guard SpeechTranscriber.isAvailable else { throw Failure.unavailable }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else {
            throw Failure.unsupportedLanguage(requested.identifier(.bcp47))
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                            attributeOptions: [.audioTimeRange, .transcriptionConfidence])

        progress?(.preparingModel)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            let watcher = Task {
                while !Task.isCancelled {
                    progress?(.downloadingModel(request.progress.fractionCompleted))
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            defer { watcher.cancel() }
            try await request.downloadAndInstall()
        }

        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.processingFormat.sampleRate

        let context = AnalysisContext()
        if !vocabulary.isEmpty { context.contextualStrings[.general] = Array(vocabulary.prefix(500)) }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try? await analyzer.setContext(context)

        let collector = Task { () throws -> [TimedWord] in
            var words: [TimedWord] = []
            for try await result in transcriber.results {
                for run in result.text.runs {
                    guard let range = run.audioTimeRange else { continue }
                    let text = String(result.text[run.range].characters)
                    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    words.append(TimedWord(text: text.trimmingCharacters(in: .whitespaces),
                                           start: range.start.seconds, end: range.end.seconds,
                                           timing: .heard, confidence: run.transcriptionConfidence))
                }
                if duration > 0 { progress?(.transcribing(min(result.range.end.seconds / duration, 1))) }
            }
            return words
        }

        do {
            try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
        } catch {
            collector.cancel()
            throw error
        }
        let words = try await collector.value.sorted { $0.start < $1.start }
        progress?(.transcribing(1))
        return (words, duration)
    }

    /// The best locale for a hint: its `media-language` front matter, else the Mac's language.
    public static func locale(for hint: LyricsHint?) -> Locale {
        if let tag = hint?.languageTag, !tag.isEmpty { return Locale(identifier: tag) }
        return Locale.current
    }
}

/// One call that does the whole job: transcribe, then line up with the hint (if any).
public enum Pipeline {
    public struct Settings: Sendable {
        public var engine: Engine = .apple
        /// A language tag (`en-US`, or `en` for Whisper). Empty means automatic: the lyrics'
        /// `media-language`, else the Mac's language (Apple) or detection (Whisper).
        public var language = ""
        public var whisperModel = WhisperModel.named(WhisperModel.defaultVariant)
        /// Steer Apple's recognizer with the lyrics' words. (Whisper ignores this; see below.)
        public var useLyricsAsHint = true
        public init() {}
    }

    public static func run(audio: URL, hintText: String, settings: Settings = .init(),
                           progress: (@Sendable (Transcriber.Progress) -> Void)? = nil) async throws -> (SongProject, Aligner.Report?) {
        let hint = LyricsHint(parsing: hintText)
        let words: [TimedWord], duration: Double, languageUsed: String
        switch settings.engine {
        case .apple:
            let locale = settings.language.isEmpty ? Transcriber.locale(for: hint) : Locale(identifier: settings.language)
            (words, duration) = try await Transcriber.transcribe(
                fileAt: audio, locale: locale, vocabulary: settings.useLyricsAsHint ? hint.vocabulary : [], progress: progress)
            languageUsed = locale.identifier(.bcp47)
        case .whisper:
            let requested = settings.language.isEmpty ? (hint.languageTag ?? "") : settings.language
            let code = requested.isEmpty ? nil : WhisperEngine.whisperCode(for: requested)
            // Lyrics are not used as a Whisper prompt: in testing it made Whisper repeat itself and
            // collapse word timings. The lyrics still steer the result through alignment.
            let prompt: String? = nil
            (words, duration, languageUsed) = try await WhisperEngine.transcribe(
                fileAt: audio, model: settings.whisperModel, language: code, prompt: prompt, progress: progress)
        case .omnilingual:
            // The CTC model needs no language; the choice (or the lyrics' language) only labels the project.
            let requested = settings.language.isEmpty ? (hint.languageTag ?? "") : settings.language
            (words, duration) = try await OmnilingualEngine.transcribe(fileAt: audio, progress: progress)
            languageUsed = requested.isEmpty ? "und" : requested
        }
        let title = hint.metadata["title"].flatMap { $0.isEmpty ? nil : $0 } ?? audio.deletingPathExtension().lastPathComponent
        var project = SongProject(title: title,
                                  audioPath: audio.path, localeIdentifier: languageUsed,
                                  lyricsHint: hintText, recognized: words, duration: duration)
        project.engine = settings.engine
        project.whisperModel = settings.engine == .whisper ? settings.whisperModel.variant : nil
        if hint.isEmpty {
            project.lines = Aligner.linesFromTranscript(words)
            return (project, nil)
        }
        let (lines, report) = Aligner.align(hint: hint, recognized: words, duration: duration)
        project.lines = lines
        return (project, report)
    }
}
