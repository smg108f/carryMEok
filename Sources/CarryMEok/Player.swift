import AVFoundation
import Foundation
import Observation

/// Plays the vocals and an optional backing track in sync, and publishes the playhead about
/// 30 times a second for highlighting. Both tracks go through one time-pitch unit, so speed and
/// key changes apply to them together. Muting turns a track's volume down but keeps it running,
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
            timePitch.rate = rate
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

    /// Key change in semitones, -12 to +12. The speed stays the same.
    var semitones = 0 {
        didSet {
            let clamped = min(max(semitones, Self.semitoneRange.lowerBound), Self.semitoneRange.upperBound)
            if clamped != semitones { semitones = clamped; return }
            timePitch.pitch = Float(semitones * 100)
        }
    }
    static let semitoneRange = -12...12

    /// A–B loop: while set, playback repeats this stretch of the song.
    var loop: ClosedRange<Double>? {
        didSet {
            guard isPlaying else { return }
            if let loop, !loop.contains(currentTime) { seek(to: loop.lowerBound) } else { seek(to: currentTime) }
        }
    }

    /// Set the loop's start (A) or end (B), keeping the other end when there is one.
    func setLoop(start: Double? = nil, end: Double? = nil) {
        let a = start ?? loop?.lowerBound ?? 0
        let b = end ?? loop?.upperBound ?? duration
        let lo = max(min(a, b), 0), hi = min(max(a, b), duration)
        loop = hi - lo >= 0.3 ? lo...hi : nil
    }

    var vocalsMuted = false { didSet { vocals.node.volume = vocalsMuted ? 0 : 1 } }
    var backingMuted = false { didSet { backing.node.volume = backingMuted ? 0 : 1 } }

    /// One track: a player node and the file it plays.
    final class Track {
        let node = AVAudioPlayerNode()
        var file: AVAudioFile?
        var duration: Double { file.map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0 }
    }

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let submix = AVAudioMixerNode()
    @ObservationIgnored private let timePitch = AVAudioUnitTimePitch()
    @ObservationIgnored private let vocals = Track()
    @ObservationIgnored private let backing = Track()
    /// Where in the song the current scheduled segments start, in seconds.
    @ObservationIgnored private var segmentStart: Double = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var configObserver: NSObjectProtocol?

    init() {
        engine.attach(submix)
        engine.attach(timePitch)
        engine.attach(vocals.node)
        engine.attach(backing.node)
        engine.connect(submix, to: timePitch, format: nil)
        engine.connect(timePitch, to: engine.mainMixerNode, format: nil)
        // The output device changed (headphones plugged in…): restart where we were.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let wasPlaying = self.isPlaying
                self.tick()
                self.stop()
                self.startEngine()
                if wasPlaying { self.play() }
            }
        }
    }

    private var tracks: [Track] { [vocals, backing].filter { $0.file != nil } }

    private func attach(_ url: URL, to track: Track) throws {
        let file = try AVAudioFile(forReading: url)
        engine.disconnectNodeOutput(track.node)
        track.file = file
        engine.connect(track.node, to: submix, format: file.processingFormat)
        startEngine()
    }

    private func startEngine() {
        guard !engine.isRunning else { return }
        engine.prepare()
        try? engine.start()
    }

    /// Load the vocals track (the one the lyrics are timed against).
    func load(_ url: URL) throws {
        stop()
        try attach(url, to: vocals)
        didChangeTracks(resumeAt: 0, play: false)
    }

    /// Load a backing (instrumental) track to play along with the vocals.
    func loadBacking(_ url: URL) throws {
        let t = currentTime, wasPlaying = isPlaying
        stop()
        try attach(url, to: backing)
        didChangeTracks(resumeAt: t, play: wasPlaying)
    }

    func unloadBacking() {
        let t = currentTime, wasPlaying = isPlaying
        stop()
        backing.file = nil
        didChangeTracks(resumeAt: t, play: wasPlaying)
    }

    func unload() {
        stop()
        vocals.file = nil
        backing.file = nil
        didChangeTracks(resumeAt: 0, play: false)
    }

    private func didChangeTracks(resumeAt t: Double, play shouldPlay: Bool) {
        hasBacking = backing.file != nil
        isLoaded = !tracks.isEmpty
        duration = tracks.map(\.duration).max() ?? 0
        seek(to: t)
        if shouldPlay { play() }
    }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard isLoaded else { return }
        if currentTime >= duration - 0.05 { currentTime = 0 }
        if let loop, !(loop.lowerBound..<loop.upperBound - 0.05).contains(currentTime) { currentTime = loop.lowerBound }
        startEngine()
        startAll(at: currentTime)
        isPlaying = true
        startTimer()
    }

    func pause() {
        tick()
        stopNodes()
        isPlaying = false
        timer?.invalidate(); timer = nil
    }

    func stop() {
        stopNodes()
        isPlaying = false
        timer?.invalidate(); timer = nil
    }

    private func stopNodes() { [vocals, backing].forEach { $0.node.stop() } }

    func seek(to t: Double) {
        let clamped = min(max(t, 0), duration)
        currentTime = clamped
        if isPlaying {
            stopNodes()
            startAll(at: clamped)
        }
    }

    func skip(_ delta: Double) { seek(to: currentTime + delta) }

    /// Schedule every track from `t` and start them on the same tick of the host clock.
    private func startAll(at t: Double) {
        segmentStart = t
        let when = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.05))
        for track in tracks {
            guard let file = track.file else { continue }
            let sr = file.processingFormat.sampleRate
            let first = AVAudioFramePosition(t * sr)
            guard first < file.length - 256 else { continue }
            // Stop at the loop's end, so nothing past B is heard before jumping back.
            var last = file.length
            if let loop, t < loop.upperBound { last = min(last, AVAudioFramePosition(loop.upperBound * sr)) }
            guard last > first else { continue }
            track.node.scheduleSegment(file, startingFrame: first, frameCount: AVAudioFrameCount(last - first),
                                       at: nil, completionHandler: nil)
            track.node.play(at: when)
        }
    }

    /// Song position of one track, from its node's render clock.
    private func position(of track: Track) -> Double? {
        guard let file = track.file, track.node.isPlaying,
              let nodeTime = track.node.lastRenderTime, nodeTime.isSampleTimeValid,
              let playerTime = track.node.playerTime(forNodeTime: nodeTime) else { return nil }
        return segmentStart + max(Double(playerTime.sampleTime), 0) / file.processingFormat.sampleRate
    }

    /// Current position of each loaded track, for checking they stay together.
    var trackPositions: [String: Double] {
        var out: [String: Double] = [:]
        if let v = position(of: vocals) { out["vocals"] = v }
        if let b = position(of: backing) { out["backing"] = b }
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
        guard isPlaying else { return }
        // Follow whichever track is still running (the backing may be longer than the vocals).
        let positions = tracks.compactMap { track -> Double? in
            guard let p = position(of: track), p < track.duration else { return nil }
            return p
        }
        if let loop, let lead = positions.max() ?? Optional(currentTime), lead >= loop.upperBound - 0.01,
           segmentStart < loop.upperBound {
            // Back to A.
            stopNodes()
            currentTime = loop.lowerBound
            startAll(at: loop.lowerBound)
        } else if let lead = positions.max() {
            currentTime = min(lead, duration)
        } else if currentTime > segmentStart + 0.2 || positions.isEmpty && engine.isRunning && currentTime >= duration - 0.1 {
            currentTime = duration
            stop()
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
