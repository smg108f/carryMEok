import Accelerate
import AVFoundation
import Foundation

/// A musical key such as A minor, with note-naming helpers.
public struct MusicalKey: Hashable, Sendable, CustomStringConvertible {
    /// The home note: 0 = C, 1 = C♯/D♭ … 11 = B.
    public var tonic: Int
    public var isMinor: Bool

    public init(tonic: Int, isMinor: Bool) {
        self.tonic = ((tonic % 12) + 12) % 12
        self.isMinor = isMinor
    }

    /// The home note's name, spelled the way that key is usually written (B♭ major, F♯ minor).
    public var tonicName: String {
        let major = ["C", "D♭", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
        let minor = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "G♯", "A", "B♭", "B"]
        return (isMinor ? minor : major)[tonic]
    }

    /// e.g. `A minor`.
    public var description: String { "\(tonicName) \(isMinor ? "minor" : "major")" }

    /// The same kind of key, moved up or down by semitones.
    public func shifted(by semitones: Int) -> MusicalKey { MusicalKey(tonic: tonic + semitones, isMinor: isMinor) }

    /// The major or minor key that uses the same notes (A minor ↔ C major).
    public var relative: MusicalKey { isMinor ? MusicalKey(tonic: tonic + 3, isMinor: false) : MusicalKey(tonic: tonic - 3, isMinor: true) }
}

public enum NoteName {
    static let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    /// A MIDI note number as a name with its octave, e.g. 57 → `A3` (middle C is C4).
    public static func name(midi: Int) -> String { names[((midi % 12) + 12) % 12] + String(midi / 12 - 1) }
}

/// The lowest and highest notes sung, as MIDI note numbers (60 = middle C).
public struct VocalRange: Hashable, Sendable {
    public var lowest: Int
    public var highest: Int
    public init(lowest: Int, highest: Int) { self.lowest = lowest; self.highest = highest }

    public var semitones: Int { highest - lowest }
    public func shifted(by n: Int) -> VocalRange { VocalRange(lowest: lowest + n, highest: highest + n) }
    /// e.g. `E3 to A4`.
    public var description: String { "\(NoteName.name(midi: lowest)) to \(NoteName.name(midi: highest))" }

    /// The span in plain words, e.g. `17 semitones, about 1½ octaves`.
    public var spanDescription: String {
        let octaves = Double(semitones) / 12
        let rounded = (octaves * 2).rounded() / 2
        let whole = Int(rounded)
        let text: String
        if rounded < 1 { text = "under an octave" }
        else if rounded == Double(whole) { text = whole == 1 ? "about 1 octave" : "about \(whole) octaves" }
        else { text = "about \(whole)½ octaves" }
        return "\(semitones) semitones, \(text)"
    }

    /// Typical voice types, as rough guides for people who don't know their range.
    public static let voiceTypes: [(name: String, range: VocalRange)] = [
        ("bass", VocalRange(lowest: 40, highest: 64)),       // E2–E4
        ("baritone", VocalRange(lowest: 45, highest: 69)),   // A2–A4
        ("tenor", VocalRange(lowest: 48, highest: 72)),      // C3–C5
        ("alto", VocalRange(lowest: 53, highest: 77)),       // F3–F5
        ("mezzo-soprano", VocalRange(lowest: 57, highest: 81)), // A3–A5
        ("soprano", VocalRange(lowest: 60, highest: 84)),    // C4–C6
    ]

    /// Voice types whose typical range covers this one.
    public var fittingVoiceTypes: [String] {
        Self.voiceTypes.filter { $0.range.lowest <= lowest && $0.range.highest >= highest }.map(\.name)
    }
}

/// What the key detector found.
public struct KeyAnalysis: Sendable {
    /// The key of the whole song: the harmony (backing and vocals together, or the vocals file
    /// alone) and the sung melody combined.
    public var songKey: MusicalKey?
    /// The key the vocal melody fits best. Usually the same as the song's.
    public var vocalKey: MusicalKey?
    /// The lowest and highest notes sung, ignoring brief slips.
    public var range: VocalRange?
    /// 0...1: how clearly the song's key stood out from the others.
    public var confidence: Double
    /// A close second choice, when the song could be heard either way.
    public var alternative: MusicalKey?
}

/// Finds a song's key and the vocal's range, entirely on this Mac.
///
/// The key comes from how much each of the 12 notes is heard (a chromagram), compared against the
/// Krumhansl–Kessler profiles of every major and minor key. The range comes from following the pitch
/// of the vocal (McLeod's normalized square difference function) and taking the low and high notes
/// that are actually held, not stray blips.
public enum KeyDetector {
    static let sampleRate = 11025.0

    public static func analyze(vocals: URL, backing: URL?) async throws -> KeyAnalysis {
        try await Task.detached(priority: .utility) {
            let voice = try loadMono(vocals)
            let pitches = pitchTrack(voice, sampleRate: sampleRate)
            var mixed = voice
            if let backing {
                let music = try loadMono(backing)
                if music.count > mixed.count { mixed += [Float](repeating: 0, count: music.count - mixed.count) }
                vDSP.add(mixed[0..<music.count], music, result: &mixed[0..<music.count])
            }
            var chroma = chromagram(mixed, sampleRate: sampleRate)
            var histogram = [Double](repeating: 0, count: 12)
            for p in pitches where p.isFinite { histogram[((Int(p.rounded()) % 12) + 12) % 12] += 1 }
            // The sung melody counts as much as the harmony: an isolated vocal's spectrum is
            // mostly overtones, and its notes alone say a lot about the key.
            let cSum = chroma.reduce(0, +), hSum = histogram.reduce(0, +)
            if cSum > 0, hSum > 0 { chroma = (0..<12).map { chroma[$0] / cSum + histogram[$0] / hSum } }
            let ranked = rankKeys(chroma)
            // A flat or empty profile (silence, noise, a hum) matches no key at all: say so.
            let best = ranked.first.flatMap { $0.score.isFinite && $0.score > 0 ? $0.key : nil }
            var result = KeyAnalysis(songKey: best, vocalKey: nil, range: nil, confidence: 0, alternative: nil)
            if best != nil, ranked.count > 1 {
                let gap = ranked[0].score - ranked[1].score
                result.confidence = min(max(gap * 8, 0), 1) * min(max(ranked[0].score, 0), 1)
                if gap < 0.04 { result.alternative = ranked[1].key }
            }
            if !pitches.isEmpty {
                result.vocalKey = rankKeys(histogram).first.flatMap { $0.score > 0 ? $0.key : nil }
                result.range = range(of: pitches)
            }
            return result
        }.value
    }

    // MARK: Audio

    /// The file as mono samples, at 11,025 Hz unless asked otherwise.
    static func loadMono(_ url: URL, sampleRate: Double = KeyDetector.sampleRate) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
        guard let converter = AVAudioConverter(from: file.processingFormat, to: target) else { return [] }
        converter.downmix = true
        let chunk: AVAudioFrameCount = 32768
        let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk)!
        let outCapacity = AVAudioFrameCount(Double(chunk) * sampleRate / file.processingFormat.sampleRate) + 1024
        var samples: [Float] = []
        let expected = Double(file.length) * sampleRate / file.processingFormat.sampleRate
        if expected.isFinite, expected > 0, expected < 1e9 { samples.reserveCapacity(Int(expected) + 1024) }
        var done = false
        while !done {
            let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: outCapacity)!
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, outStatus in
                if file.framePosition >= file.length { outStatus.pointee = .endOfStream; return nil }
                do { try file.read(into: input, frameCount: chunk) } catch { outStatus.pointee = .endOfStream; return nil }
                outStatus.pointee = .haveData
                return input
            }
            if let error { throw error }
            if let ch = output.floatChannelData, output.frameLength > 0 {
                // Damaged or unusual files can decode to NaN or infinite samples; treat those as silence.
                samples.append(contentsOf: UnsafeBufferPointer(start: ch[0], count: Int(output.frameLength)).map { $0.isFinite ? $0 : 0 })
            }
            if status == .endOfStream || status == .error || output.frameLength == 0 { done = true }
        }
        return samples
    }

    // MARK: Pitch

    /// The pitch of each clearly pitched, loud-enough moment, as fractional MIDI note numbers.
    static func pitchTrack(_ x: [Float], sampleRate sr: Double, window: Int = 1024, hop: Int = 256) -> [Double] {
        guard x.count > window * 2 else { return [] }
        let n = window * 2
        guard let forward = try? vDSP.DiscreteFourierTransform(count: n, direction: .forward, transformType: .complexComplex, ofType: Float.self),
              let inverse = try? vDSP.DiscreteFourierTransform(count: n, direction: .inverse, transformType: .complexComplex, ofType: Float.self)
        else { return [] }
        let minLag = Int(sr / 1100), maxLag = min(Int(sr / 65), window - 1)

        // Skip quiet frames: anything well below the loud parts of the track.
        var energies: [Float] = []
        for start in stride(from: 0, to: x.count - window, by: hop) {
            energies.append(vDSP.sumOfSquares(x[start..<start + window]))
        }
        let sorted = energies.sorted()
        let loud = sorted[Int(Double(sorted.count - 1) * 0.9)]
        let floor = loud * 0.02
        let zeros = [Float](repeating: 0, count: n)

        var out: [Double] = []
        for (f, start) in stride(from: 0, to: x.count - window, by: hop).enumerated() where energies[f] > floor && energies[f] > 0 {
            let frame = Array(x[start..<start + window]) + [Float](repeating: 0, count: window)
            let spec = forward.transform(real: frame, imaginary: zeros)
            let power = vDSP.add(vDSP.square(spec.real), vDSP.square(spec.imaginary))
            let r = inverse.transform(real: power, imaginary: zeros).real // autocorrelation × n

            // m(τ) = Σ x[j]² + x[j+τ]² over the overlap, built up incrementally.
            var m = Double(2 * energies[f])
            var nsdf = [Double](repeating: 0, count: maxLag + 1)
            nsdf[0] = 1
            for tau in 1...maxLag {
                let a = Double(frame[tau - 1]), b = Double(frame[window - tau])
                m -= a * a + b * b
                let v = m > 1e-9 ? 2 * Double(r[tau]) / Double(n) / m : 0
                nsdf[tau] = v.isFinite ? min(max(v, -1), 1) : 0
            }
            // Peaks after the first dip below zero; take the first one close to the highest.
            var peaks: [(Int, Double)] = []
            var tau = 1
            while tau <= maxLag, nsdf[tau] > 0 { tau += 1 }
            while tau < maxLag {
                while tau < maxLag, nsdf[tau] <= 0 { tau += 1 }
                var best = tau
                while tau < maxLag, nsdf[tau] > 0 { if nsdf[tau] > nsdf[best] { best = tau }; tau += 1 }
                if best >= minLag, best < maxLag, nsdf[best] > 0 { peaks.append((best, nsdf[best])) }
            }
            guard let top = peaks.map(\.1).max(), top > 0.8,
                  let pick = peaks.first(where: { $0.1 >= top * 0.9 }) else { continue }
            // Parabolic interpolation for a finer lag.
            let t = pick.0
            let (a, b, c) = (nsdf[t - 1], nsdf[t], nsdf[t + 1])
            let denom = a - 2 * b + c
            var lag = Double(t)
            if denom.isFinite, abs(denom) > 1e-9 {
                let shift = 0.5 * (a - c) / denom
                if shift.isFinite, abs(shift) < 1 { lag += shift }
            }
            guard lag > 1 else { continue }
            let midi = 69 + 12 * log2(sr / lag / 440)
            // Only real, singable notes (about 30 Hz to 4 kHz); anything else is noise.
            if midi.isFinite, (24.0...108.0).contains(midi) { out.append(midi) }
        }
        return out
    }

    /// The lowest and highest notes held, ignoring the bottom and top 3% of pitched moments
    /// (breaths, slides and octave slips).
    static func range(of pitches: [Double]) -> VocalRange? {
        guard pitches.count >= 20 else { return nil }
        let notes = pitches.filter(\.isFinite).map { Int($0.rounded()) }.sorted()
        guard notes.count >= 20 else { return nil }
        let lo = notes[Int(Double(notes.count - 1) * 0.03)]
        let hi = notes[Int(Double(notes.count - 1) * 0.97)]
        return VocalRange(lowest: lo, highest: hi)
    }

    // MARK: Key

    /// How much of each of the 12 notes is heard over the song, each moment counting equally.
    static func chromagram(_ x: [Float], sampleRate sr: Double, window: Int = 4096, hop: Int = 2048) -> [Double] {
        var chroma = [Double](repeating: 0, count: 12)
        guard x.count > window,
              let dft = try? vDSP.DiscreteFourierTransform(count: window, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        else { return chroma }
        let hann = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: window, isHalfWindow: false)
        let zeros = [Float](repeating: 0, count: window)
        // Bin → pitch class, for 55 Hz to 1.76 kHz (A1 to A6).
        var binClass = [Int](repeating: -1, count: window / 2)
        for k in 1..<window / 2 {
            let f = Double(k) * sr / Double(window)
            guard f >= 55, f <= 1760 else { continue }
            binClass[k] = ((Int((69 + 12 * log2(f / 440)).rounded()) % 12) + 12) % 12
        }
        for start in stride(from: 0, to: x.count - window, by: hop) {
            let frame = vDSP.multiply(Array(x[start..<start + window]), hann)
            let spec = dft.transform(real: frame, imaginary: zeros)
            var c = [Double](repeating: 0, count: 12)
            for k in 1..<window / 2 where binClass[k] >= 0 {
                let re = spec.real[k], im = spec.imaginary[k]
                let mag = Double((re * re + im * im).squareRoot())
                guard mag.isFinite else { continue }
                c[binClass[k]] += mag
            }
            let total = c.reduce(0, +)
            guard total > 1e-3 else { continue }
            for i in 0..<12 { chroma[i] += c[i] / total }
        }
        return chroma
    }

    static let majorProfile: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    static let minorProfile: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    /// Every major and minor key, best match first, scored by correlation with its profile.
    static func rankKeys(_ chroma: [Double]) -> [(key: MusicalKey, score: Double)] {
        let total = chroma.reduce(0, +)
        guard total.isFinite, total > 0, chroma.allSatisfy(\.isFinite) else { return [] }
        var scores: [(MusicalKey, Double)] = []
        for tonic in 0..<12 {
            for minor in [false, true] {
                let profile = minor ? minorProfile : majorProfile
                let rotated = (0..<12).map { profile[((($0 - tonic) % 12) + 12) % 12] }
                scores.append((MusicalKey(tonic: tonic, isMinor: minor), correlation(chroma, rotated)))
            }
        }
        return scores.sorted { $0.1 > $1.1 }.map { (key: $0.0, score: $0.1) }
    }

    static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let ma = a.reduce(0, +) / Double(a.count), mb = b.reduce(0, +) / Double(b.count)
        var num = 0.0, da = 0.0, db = 0.0
        for i in a.indices {
            num += (a[i] - ma) * (b[i] - mb)
            da += (a[i] - ma) * (a[i] - ma)
            db += (b[i] - mb) * (b[i] - mb)
        }
        return da > 0 && db > 0 ? num / (da * db).squareRoot() : 0
    }
}
