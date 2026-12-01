import AVFoundation
import Foundation
import WhisperKit

/// Which speech recognizer to use. Both run entirely on this Mac.
public enum Engine: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Apple's built-in SpeechAnalyzer. Fast, no extra download for languages already on the Mac.
    case apple
    /// OpenAI's Whisper model run locally through Argmax's WhisperKit (MIT). The model is downloaded
    /// once, on first use; audio is never uploaded.
    case whisper

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .apple: "Apple (built in)"
        case .whisper: "WhisperKit"
        }
    }
}

/// Whisper model sizes offered in the app. Bigger is slower and more accurate.
public struct WhisperModel: Identifiable, Hashable, Sendable {
    /// Folder name suffix in the `argmaxinc/whisperkit-coreml` model repository.
    public let variant: String
    public let title: String
    public let approximateSize: String
    public var id: String { variant }

    public static let all: [WhisperModel] = [
        WhisperModel(variant: "tiny", title: "Tiny", approximateSize: "75 MB"),
        WhisperModel(variant: "base", title: "Base", approximateSize: "145 MB"),
        WhisperModel(variant: "small", title: "Small", approximateSize: "480 MB"),
        WhisperModel(variant: "large-v3-v20240930_626MB", title: "Large v3 Turbo (compressed)", approximateSize: "630 MB"),
        WhisperModel(variant: "large-v3-v20240930_turbo", title: "Large v3 Turbo", approximateSize: "1.6 GB"),
    ]

    public static let defaultVariant = "small"

    public static func named(_ variant: String) -> WhisperModel {
        all.first { $0.variant == variant } ?? all.first { $0.variant == defaultVariant }!
    }

    /// e.g. `Small · 480 MB`.
    public var label: String { "\(title) · \(approximateSize)" }
}

public enum WhisperEngine {
    public static let modelRepo = "argmaxinc/whisperkit-coreml"

    /// Where downloaded Whisper models are kept: `~/Library/Application Support/CarryMEok/Whisper`.
    public static var storage: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("CarryMEok/Whisper", isDirectory: true)
    }

    static func localFolder(for model: WhisperModel) -> URL {
        storage.appendingPathComponent("models/\(modelRepo)/openai_whisper-\(model.variant)", isDirectory: true)
    }

    /// True when the model has been downloaded before.
    public static func isDownloaded(_ model: WhisperModel) -> Bool {
        let folder = localFolder(for: model)
        let items = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return items.contains { $0.hasSuffix(".mlmodelc") }
    }

    /// Whisper's languages as codes like `en`, `fr`, sorted by label.
    public static var languages: [LanguageOption] {
        Set(Constants.languages.values)
            .map { LanguageOption(code: $0, isInstalled: true) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    /// The Whisper code (`en`) for a tag like `en-US`, if Whisper knows the language.
    public static func whisperCode(for tag: String) -> String? {
        let code = Locale(identifier: tag).language.languageCode?.identifier ?? tag
        return Constants.languageCodes.contains(code) ? code : nil
    }

    /// Whisper writes things like `[MUSIC]`, `(music)`, `[BLANK_AUDIO]` or `<|...|>` for non-speech.
    static func isNonSpeechMarker(_ text: String) -> Bool {
        text.hasPrefix("<|") || text.hasPrefix("[") || text.hasPrefix("(") || text.hasSuffix("]") || text.hasSuffix(")")
            || text.hasPrefix("_") || text.hasPrefix("♪")
    }

    /// Transcribe a file with Whisper.
    ///
    /// - Parameters:
    ///   - language: a Whisper language code such as `en`, or nil to let Whisper detect it.
    ///   - prompt: text to prime the decoder with, e.g. the lyrics. Optional.
    public static func transcribe(fileAt url: URL, model: WhisperModel, language: String?, prompt: String? = nil,
                                  progress: (@Sendable (Transcriber.Progress) -> Void)? = nil) async throws -> (words: [TimedWord], duration: Double, language: String) {
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)

        progress?(.preparingModel)
        var folder = localFolder(for: model)
        if !isDownloaded(model) {
            folder = try await WhisperKit.download(variant: model.variant, downloadBase: storage, from: modelRepo) { p in
                progress?(.downloadingModel(p.fractionCompleted))
            }
        }
        progress?(.preparingModel)
        let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: storage,
                                      verbose: false, logLevel: .error, prewarm: false, load: true, download: false)
        let whisper = try await WhisperKit(config)

        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.processingFormat.sampleRate

        var promptTokens: [Int]?
        if let prompt, !prompt.isEmpty, let tokenizer = whisper.tokenizer {
            let limit = tokenizer.specialTokens.specialTokenBegin
            let tokens = tokenizer.encode(text: " " + prompt).filter { $0 < limit }
            // Whisper's prompt window is about 224 tokens; keep the start of the lyrics.
            promptTokens = Array(tokens.prefix(200))
        }

        let options = DecodingOptions(
            verbose: false, task: .transcribe, language: language, temperature: 0,
            usePrefillPrompt: true, detectLanguage: language == nil, skipSpecialTokens: true,
            withoutTimestamps: false, wordTimestamps: true, promptTokens: promptTokens,
            // Whole-file decoding: on sung vocals, VAD chunking dropped whole verses as [MUSIC].
            chunkingStrategy: ChunkingStrategy.none)

        let whisperProgress = whisper.progress
        let watched = whisperProgress
        let progressWatcher = Task { @Sendable in
            while !Task.isCancelled {
                progress?(.transcribing(watched.fractionCompleted))
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        defer { progressWatcher.cancel() }

        let results = try await whisper.transcribe(audioPath: url.path, decodeOptions: options)
        var words: [TimedWord] = []
        for result in results {
            for segment in result.segments {
                for w in segment.words ?? [] {
                    let text = w.word.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, !isNonSpeechMarker(text) else { continue }
                    words.append(TimedWord(text: text, start: Double(w.start), end: Double(w.end),
                                           timing: .heard, confidence: Double(w.probability)))
                }
            }
        }
        words.sort { $0.start < $1.start }
        progress?(.transcribing(1))
        await whisper.unloadModels()
        return (words, duration, results.first?.language ?? language ?? "")
    }
}
