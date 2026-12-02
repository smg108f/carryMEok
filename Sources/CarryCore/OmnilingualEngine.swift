import Accelerate
import CoreML
import Foundation

/// Meta's Omnilingual ASR (Apache 2.0), run locally with Core ML.
///
/// carryMEok uses the CTC 300M model: a wav2vec 2.0 encoder with a CTC head, about 1,600 languages,
/// and no language hint needed. CTC scores every 20 ms of audio, so word times come straight from
/// the model's own frames. The Core ML conversion (8-bit palettized weights, 10-second windows) is
/// `aufklarer/Omnilingual-ASR-CTC-300M-CoreML-INT8-10s` on Hugging Face, also Apache 2.0; it is
/// downloaded once into the models folder chosen in Settings. Audio never leaves the Mac.
public enum OmnilingualEngine {
    public static let repo = "aufklarer/Omnilingual-ASR-CTC-300M-CoreML-INT8-10s"
    public static let modelTitle = "CTC 300M (8-bit)"
    public static let approximateSize = "330 MB"
    static let modelName = "omnilingual-ctc-300m-int8.mlmodelc"
    static let files = [
        "\(modelName)/analytics/coremldata.bin",
        "\(modelName)/coremldata.bin",
        "\(modelName)/model.mil",
        "\(modelName)/weights/weight.bin",
        "tokenizer.model",
        "config.json",
    ]

    static let sampleRate = 16_000.0
    /// Samples per CTC frame (20 ms).
    static let hop = 320
    /// The model's fixed input: 10 seconds.
    static let window = 160_000
    /// The CTC blank shares the tokenizer's pad id.
    static let blank = 1
    static let specialIds: Set<Int> = [0, 1, 2, 3]

    /// Where the model lives: inside the Whisper models folder, so Settings manages both.
    public static var folder: URL {
        WhisperEngine.storage.appendingPathComponent("models/omnilingual/ctc-300m-int8", isDirectory: true)
    }

    public static var isDownloaded: Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }

    public static func delete() throws { try FileManager.default.removeItem(at: folder) }

    /// The languages it lists, as BCP 47 tags with script (`en-Latn`, `quz-Latn`), sorted by label.
    public static let languages: [LanguageOption] = {
        OmnilingualLanguageList.ids
            .map { id in
                let code = tag(for: id)
                let label = LanguageOption.label(for: code)
                // macOS has no name for many of these; use Meta's list's name, e.g. "Aari (aiw-Latn)".
                if label == code, let name = OmnilingualLanguageList.names[String(id.prefix(3))] {
                    return LanguageOption(code: code, label: "\(name) (\(code))", isInstalled: true)
                }
                return LanguageOption(code: code, label: label, isInstalled: true)
            }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }()

    /// `eng_Latn` → `en-Latn`; `quz_Latn` → `quz-Latn`.
    public static func tag(for id: String) -> String {
        let parts = id.split(separator: "_").map(String.init)
        guard parts.count == 2 else { return id }
        let short = Locale.LanguageCode(parts[0]).identifier(.alpha2) ?? parts[0]
        return "\(short)-\(parts[1])"
    }

    // MARK: Download

    static func download(progress: (@Sendable (Double) -> Void)?) async throws {
        guard WhisperEngine.isStorageAvailable else { throw WhisperEngine.StorageError.unavailable(WhisperEngine.storage) }
        let fm = FileManager.default
        let staging = folder.deletingLastPathComponent().appendingPathComponent(".ctc-300m-int8.partial", isDirectory: true)
        try? fm.removeItem(at: staging)
        // Sizes are only known per file, so weight progress by the big one.
        let weights: [String: Double] = ["\(modelName)/weights/weight.bin": 0.97]
        var done = 0.0
        for file in files {
            let url = URL(string: "https://huggingface.co/\(repo)/resolve/main/\(file)")!
            let (temp, response) = try await URLSession.shared.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw NSError(domain: "carryMEok", code: 1, userInfo: [NSLocalizedDescriptionKey:
                    "Couldn't download the Omnilingual model (\(file)). Check the internet connection and try again."])
            }
            let dest = staging.appendingPathComponent(file)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: temp, to: dest)
            done += weights[file] ?? 0.03 / Double(files.count - 1)
            progress?(min(done, 1))
        }
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: staging, to: folder)
    }

    // MARK: Transcription

    public static func transcribe(fileAt url: URL,
                                  progress: (@Sendable (Transcriber.Progress) -> Void)? = nil) async throws -> (words: [TimedWord], duration: Double) {
        guard WhisperEngine.isStorageAvailable else { throw WhisperEngine.StorageError.unavailable(WhisperEngine.storage) }
        progress?(.preparingModel)
        if !isDownloaded {
            try await download { f in progress?(.downloadingModel(f)) }
        }
        progress?(.preparingModel)
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        let model = try await MLModel.load(contentsOf: folder.appendingPathComponent(modelName), configuration: config)
        let vocabulary = try SentencePiece(contentsOf: folder.appendingPathComponent("tokenizer.model"))

        let samples = try KeyDetector.loadMono(url, sampleRate: sampleRate)
        let duration = Double(samples.count) / sampleRate
        var words: [TimedWord] = []
        var start = 0
        let cuts = cutPoints(samples)
        for (i, end) in cuts.enumerated() {
            try Task.checkCancellation()
            progress?(.transcribing(Double(i) / Double(max(cuts.count, 1))))
            let frames = try logitsArgmax(model: model, samples: Array(samples[start..<end]))
            words += decode(frames, vocabulary: vocabulary, offset: Double(start) / sampleRate)
            start = end
        }
        progress?(.transcribing(1))
        return (words, duration)
    }

    /// Window ends: at most 10 s apart, each placed at the quietest 20 ms in the window's last
    /// 2.5 s, so a word is rarely cut in half.
    static func cutPoints(_ x: [Float]) -> [Int] {
        var cuts: [Int] = []
        var start = 0
        while start < x.count {
            var end = min(start + window, x.count)
            if end < x.count {
                var best = end, bestEnergy = Float.infinity
                var i = start + window - 40_000
                while i + hop <= end {
                    var e: Float = 0
                    x.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + i, 1, &e, vDSP_Length(hop)) }
                    if e < bestEnergy { bestEnergy = e; best = i + hop / 2 }
                    i += hop
                }
                end = best
            }
            cuts.append(end)
            start = end
        }
        return cuts
    }

    /// The best token and its probability for each 20 ms frame of one window.
    static func logitsArgmax(model: MLModel, samples chunk: [Float]) throws -> [(token: Int, p: Double)] {
        var x = normalized(chunk)
        let valid = min((chunk.count + hop - 1) / hop, window / hop)
        x += [Float](repeating: 0, count: window - x.count)
        let input = try MLMultiArray(shape: [1, NSNumber(value: window)], dataType: .float32)
        x.withUnsafeBufferPointer { src in
            input.dataPointer.bindMemory(to: Float.self, capacity: window).update(from: src.baseAddress!, count: window)
        }
        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": input]))
        guard let logits = out.featureValue(for: "logits")?.multiArrayValue, logits.shape.count == 3 else { return [] }
        let t = logits.shape[1].intValue, v = logits.shape[2].intValue
        let st = logits.strides[1].intValue, sv = logits.strides[2].intValue
        var row = [Float](repeating: 0, count: v)
        var result: [(Int, Double)] = []
        for f in 0..<min(t, valid) {
            switch logits.dataType {
            case .float16:
                let p = logits.dataPointer.bindMemory(to: Float16.self, capacity: logits.count)
                for k in 0..<v { row[k] = Float(p[f * st + k * sv]) }
            default:
                let p = logits.dataPointer.bindMemory(to: Float.self, capacity: logits.count)
                for k in 0..<v { row[k] = p[f * st + k * sv] }
            }
            var maxValue: Float = 0
            var index: vDSP_Length = 0
            vDSP_maxvi(row, 1, &maxValue, &index, vDSP_Length(v))
            // Softmax probability of the winner, for word confidence.
            var shifted = [Float](repeating: 0, count: v)
            vDSP.add(-maxValue, row, result: &shifted)
            var count = Int32(v)
            vvexpf(&shifted, shifted, &count)
            let total = vDSP.sum(shifted)
            result.append((Int(index), total > 0 ? Double(1 / total) : 0))
        }
        return result
    }

    /// Zero mean, unit variance over the real audio (not the padding), as Meta's pipeline does.
    static func normalized(_ x: [Float]) -> [Float] {
        guard !x.isEmpty else { return x }
        let mean = vDSP.mean(x)
        let centered = vDSP.add(-mean, x)
        let variance = vDSP.meanSquare(centered)
        let scale = 1 / (variance + 1e-5).squareRoot()
        return vDSP.multiply(scale, centered)
    }

    /// Greedy CTC: collapse repeats, drop blanks, join pieces into words at the space pieces. A
    /// word starts on the frame of its first piece and ends after the frame of its last.
    static func decode(_ frames: [(token: Int, p: Double)], vocabulary: SentencePiece, offset: Double) -> [TimedWord] {
        let frameSeconds = Double(hop) / sampleRate
        var words: [TimedWord] = []
        var text = "", first = 0, last = 0, probs: [Double] = []
        func flush() {
            let t = text.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty {
                let conf = probs.isEmpty ? nil : probs.reduce(0, +) / Double(probs.count)
                words.append(TimedWord(text: t, start: offset + Double(first) * frameSeconds,
                                       end: offset + Double(last + 1) * frameSeconds, confidence: conf))
            }
            text = ""; probs = []
        }
        var previous = -1
        for (f, frame) in frames.enumerated() {
            defer { previous = frame.token }
            if frame.token == previous {
                if !specialIds.contains(frame.token), !text.isEmpty { last = f }
                continue
            }
            guard !specialIds.contains(frame.token), let piece = vocabulary.piece(frame.token), !piece.isControl else { continue }
            // The vocabulary is mostly single characters, with a space piece between words.
            let clean = piece.text.replacingOccurrences(of: "\u{2581}", with: " ")
            if clean.trimmingCharacters(in: .whitespaces).isEmpty { flush(); continue }
            if clean.hasPrefix(" ") { flush() }
            if text.isEmpty { first = f }
            text += clean.trimmingCharacters(in: .whitespaces)
            last = f
            probs.append(frame.p)
        }
        flush()
        return words
    }
}

/// Just enough of a SentencePiece model file to turn ids back into text: the list of pieces.
struct SentencePiece {
    struct Piece { let text: String; let isControl: Bool }
    let pieces: [Piece]

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        var found: [Piece] = []
        var reader = ProtoReader(bytes: [UInt8](data))
        while let (field, wire) = reader.nextKey() {
            if field == 1, wire == 2, let body = reader.lengthDelimited() {
                var inner = ProtoReader(bytes: body)
                var text = "", type: UInt64 = 1
                while let (f, w) = inner.nextKey() {
                    if f == 1, w == 2, let s = inner.lengthDelimited() { text = String(decoding: s, as: UTF8.self) }
                    else if f == 3, w == 0 { type = inner.varint() ?? 1 }
                    else { inner.skip(w) }
                }
                // Types: 1 normal, 2 unknown, 3 control, 4 user defined, 5 unused, 6 byte.
                found.append(Piece(text: text, isControl: type == 2 || type == 3 || type == 5))
            } else {
                reader.skip(wire)
            }
        }
        guard !found.isEmpty else {
            throw NSError(domain: "carryMEok", code: 2, userInfo: [NSLocalizedDescriptionKey: "The Omnilingual tokenizer file is damaged. Delete the model in Settings to download it again."])
        }
        pieces = found
    }

    func piece(_ id: Int) -> Piece? { pieces.indices.contains(id) ? pieces[id] : nil }
}

/// A minimal protocol-buffers reader.
struct ProtoReader {
    let bytes: [UInt8]
    var i = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func varint() -> UInt64? {
        var result: UInt64 = 0, shift: UInt64 = 0
        while i < bytes.count, shift < 64 {
            let b = bytes[i]; i += 1
            result |= UInt64(b & 0x7F) << shift
            if b & 0x80 == 0 { return result }
            shift += 7
        }
        return nil
    }

    mutating func nextKey() -> (Int, Int)? {
        guard i < bytes.count, let key = varint() else { return nil }
        return (Int(key >> 3), Int(key & 7))
    }

    mutating func lengthDelimited() -> [UInt8]? {
        guard let n = varint(), i + Int(n) <= bytes.count else { i = bytes.count; return nil }
        defer { i += Int(n) }
        return Array(bytes[i..<i + Int(n)])
    }

    mutating func skip(_ wire: Int) {
        switch wire {
        case 0: _ = varint()
        case 1: i += 8
        case 2: _ = lengthDelimited()
        case 5: i += 4
        default: i = bytes.count
        }
    }
}
