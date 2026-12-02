import AVFoundation
import Foundation
import Observation

/// Plays the vocals and an optional backing track in sync, and publishes the playhead about
/// 30 times a second for highlighting. Muting turns a track's volume down but keeps it running,
/// so it stays in sync when unmuted.
@MainActor @Observable
final class Player {
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    private(set) var isLoaded = false
    private(set) var hasBacking = false
    /// Playback speed, 0.5× to 2×, in 0.05 steps. The pitch stays the same.
    var rate: Float = 1 {
        didSet {
            let clamped = min(max((rate * 20).rounded() / 20, Self.rateRange.lowerBound), Self.rateRange.upperBound)
            if clamped != rate { rate = clamped; return }
            forEach { $0.rate = rate }
        }
    }
    static let rateRange: ClosedRange<Float> = 0.5...2
    static let ratePresets: [Float] = [0.5, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 2]
    func changeRate(by steps: Int) { rate += Float(steps) * 0.05 }

    /// e.g. `0.95×`, `1×`, `1.25×`.
    static func rateLabel(_ r: Float) -> String {
        var s = String(format: "%.2f", r)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s + "×"
    }
    var vocalsMuted = false { didSet { vocals?.volume = vocalsMuted ? 0 : 1 } }
    var backingMuted = false { didSet { backing?.volume = backingMuted ? 0 : 1 } }

    @ObservationIgnored private var vocals: AVAudioPlayer?
    @ObservationIgnored private var backing: AVAudioPlayer?
    @ObservationIgnored private var timer: Timer?

    private func forEach(_ body: (AVAudioPlayer) -> Void) {
        if let vocals { body(vocals) }
        if let backing { body(backing) }
    }

    private func makePlayer(_ url: URL, muted: Bool) throws -> AVAudioPlayer {
        let p = try AVAudioPlayer(contentsOf: url)
        p.enableRate = true
        p.rate = rate
        p.volume = muted ? 0 : 1
        p.prepareToPlay()
        return p
    }

    /// Load the vocals track (the one the lyrics are timed against).
    func load(_ url: URL) throws {
        let p = try makePlayer(url, muted: vocalsMuted)
        stop()
        vocals = p
        didChangeTracks(resumeAt: 0, play: false)
    }

    /// Load a backing (instrumental) track to play along with the vocals.
    func loadBacking(_ url: URL) throws {
        let p = try makePlayer(url, muted: backingMuted)
        let t = currentTime, wasPlaying = isPlaying
        stop()
        backing = p
        didChangeTracks(resumeAt: t, play: wasPlaying)
    }

    func unloadBacking() {
        let t = currentTime, wasPlaying = isPlaying
        stop()
        backing = nil
        didChangeTracks(resumeAt: t, play: wasPlaying)
    }

    func unload() {
        stop()
        vocals = nil
        backing = nil
        didChangeTracks(resumeAt: 0, play: false)
    }

    private func didChangeTracks(resumeAt t: Double, play shouldPlay: Bool) {
        hasBacking = backing != nil
        isLoaded = vocals != nil || backing != nil
        duration = max(vocals?.duration ?? 0, backing?.duration ?? 0)
        seek(to: t)
        if shouldPlay { play() }
    }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard isLoaded else { return }
        if currentTime >= duration - 0.05 { currentTime = 0 }
        startAll(at: currentTime)
        isPlaying = true
        startTimer()
    }

    func pause() {
        tick()
        forEach { $0.pause() }
        isPlaying = false
        timer?.invalidate(); timer = nil
    }

    func stop() {
        forEach { $0.stop() }
        isPlaying = false
        timer?.invalidate(); timer = nil
    }

    func seek(to t: Double) {
        let clamped = min(max(t, 0), duration)
        currentTime = clamped
        if isPlaying {
            forEach { $0.pause() }
            startAll(at: clamped)
        } else {
            forEach { $0.currentTime = min(clamped, $0.duration) }
        }
    }

    func skip(_ delta: Double) { seek(to: currentTime + delta) }

    /// Start every track that has audio at `t` on the same tick of the output clock.
    private func startAll(at t: Double) {
        let players = [vocals, backing].compactMap { $0 }
        guard let clock = players.first?.deviceCurrentTime else { return }
        let when = clock + 0.03
        for p in players {
            p.currentTime = min(t, p.duration)
            if t < p.duration - 0.01 { p.play(atTime: when) }
        }
    }

    /// Current position of each loaded track, for checking they stay together.
    var trackPositions: [String: Double] {
        var out: [String: Double] = [:]
        if let vocals { out["vocals"] = vocals.currentTime }
        if let backing { out["backing"] = backing.currentTime }
        return out
    }

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        // Follow whichever track is still running (the backing may be longer than the vocals).
        let running = [vocals, backing].compactMap { $0 }.filter(\.isPlaying)
        if let lead = running.max(by: { $0.currentTime < $1.currentTime }) {
            currentTime = lead.currentTime
        } else if isPlaying {
            currentTime = duration
            isPlaying = false
            timer?.invalidate(); timer = nil
        }
    }
}

/// A coarse loudness outline of the audio, for drawing behind the timeline.
enum Waveform {
    static func envelope(of url: URL, buckets: Int = 1500) async -> [Float] {
        await Task.detached(priority: .utility) {
            guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return [] }
            let format = file.processingFormat
            let framesPerBucket = max(Int(file.length) / buckets, 1)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(framesPerBucket)) else { return [] }
            var out: [Float] = []
            out.reserveCapacity(buckets)
            while file.framePosition < file.length {
                do { try file.read(into: buffer, frameCount: AVAudioFrameCount(framesPerBucket)) } catch { break }
                guard let ch = buffer.floatChannelData, buffer.frameLength > 0 else { break }
                var peak: Float = 0
                for c in 0..<Int(format.channelCount) {
                    let p = ch[c]
                    for i in stride(from: 0, to: Int(buffer.frameLength), by: 4) { peak = max(peak, abs(p[i])) }
                }
                out.append(peak)
            }
            let maxPeak = out.max() ?? 1
            return maxPeak > 0 ? out.map { $0 / maxPeak } : out
        }.value
    }
}
