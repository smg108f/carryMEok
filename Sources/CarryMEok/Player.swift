import AVFoundation
import Foundation
import Observation

/// Plays the audio and publishes the playhead about 30 times a second for highlighting.
@MainActor @Observable
final class Player {
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    private(set) var isLoaded = false
    var rate: Float = 1 { didSet { audio?.rate = rate } }

    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var timer: Timer?

    func load(_ url: URL) throws {
        stop()
        let p = try AVAudioPlayer(contentsOf: url)
        p.enableRate = true
        p.rate = rate
        p.prepareToPlay()
        audio = p
        duration = p.duration
        currentTime = 0
        isLoaded = true
    }

    func unload() {
        stop()
        audio = nil
        isLoaded = false
        duration = 0
        currentTime = 0
    }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard let audio else { return }
        if audio.currentTime >= audio.duration - 0.05 { audio.currentTime = 0 }
        audio.play()
        isPlaying = true
        startTimer()
    }

    func pause() {
        audio?.pause()
        isPlaying = false
        tick()
        timer?.invalidate(); timer = nil
    }

    func stop() {
        audio?.stop()
        isPlaying = false
        timer?.invalidate(); timer = nil
    }

    func seek(to t: Double) {
        guard let audio else { return }
        audio.currentTime = min(max(t, 0), audio.duration)
        currentTime = audio.currentTime
    }

    func skip(_ delta: Double) { seek(to: currentTime + delta) }

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard let audio else { return }
        currentTime = audio.currentTime
        if isPlaying, !audio.isPlaying {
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
