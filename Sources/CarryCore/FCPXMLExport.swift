import AVFoundation
import Foundation

// MARK: - Lyric video timeline (FCPXML)

/// Video frame shape for the lyric video timeline.
public enum VideoShape: String, CaseIterable, Identifiable, Sendable {
    case landscape, vertical
    public var id: String { rawValue }
    public var title: String { self == .landscape ? "Landscape 16:9 (1920×1080)" : "Vertical 9:16 (1080×1920)" }
    var size: (width: Int, height: Int) { self == .landscape ? (1920, 1080) : (1080, 1920) }
}

extension Exporter {
    static let fps = 30

    /// A Final Cut Pro XML (FCPXML 1.9) timeline for building a lyric video in DaVinci Resolve or
    /// Final Cut Pro: the song on the audio tracks, an editable title for every lyric line (and its
    /// second line) at the time it is sung, section markers, and an empty first video track for
    /// your own footage. Plain XML that points at the audio files; no editor SDK involved.
    public static func fcpxml(_ project: SongProject, _ o: ExportOptions, audio: URL?, backing: URL?) -> String {
        let lines = cues(project, o)
        let tracks = [audio, backing].compactMap { $0 }.map { (url: $0, info: audioInfo($0)) }
        let length = max(project.duration, tracks.map(\.info.duration).max() ?? 0, (lines.last?.end ?? 0) + 2)
        let (w, h) = o.videoShape.size
        let total = frames(length)

        var x = #"<?xml version="1.0" encoding="UTF-8"?>"# + "\n<!DOCTYPE fcpxml>\n"
        x += #"<fcpxml version="1.9">"# + "\n  <resources>\n"
        let formatName = o.videoShape == .landscape ? #" name="FFVideoFormat1080p30""# : ""
        x += #"    <format id="r1"\#(formatName) frameDuration="\#(100)/\#(fps * 100)s" width="\#(w)" height="\#(h)" colorSpace="1-1-1 (Rec. 709)"/>"# + "\n"
        for (i, t) in tracks.enumerated() {
            x += #"    <asset id="a\#(i + 1)" name="\#(xml(t.url.deletingPathExtension().lastPathComponent))" start="0s" duration="\#(time(frames(t.info.duration)))" hasAudio="1" audioSources="1" audioChannels="\#(t.info.channels)" audioRate="\#(t.info.sampleRate)">"# + "\n"
            x += #"      <media-rep kind="original-media" src="\#(xml(t.url.absoluteString))"/>"# + "\n    </asset>\n"
        }
        x += #"    <effect id="t1" name="Basic Title" uid=".../Titles.localized/Bumper:Opener.localized/Basic Title.localized/Basic Title.moti"/>"# + "\n"
        x += "  </resources>\n  <library>\n"
        x += #"    <event name="CarryMEok">"# + "\n"
        x += #"      <project name="\#(xml(project.title)) – Lyric Video">"# + "\n"
        x += #"        <sequence format="r1" duration="\#(time(total))" tcStart="0s" tcFormat="NDF" audioLayout="stereo" audioRate="48k">"# + "\n"
        x += "          <spine>\n"
        // The gap is the empty first video track, for your own footage. Everything else hangs off it.
        x += #"            <gap name="Your footage here" offset="0s" start="0s" duration="\#(time(total))">"# + "\n"
        for (i, t) in tracks.enumerated() {
            let role = i == 0 && tracks.count > 1 ? "dialogue" : "music"
            x += #"              <asset-clip ref="a\#(i + 1)" lane="-\#(i + 1)" offset="0s" name="\#(xml(t.url.deletingPathExtension().lastPathComponent))" start="0s" duration="\#(time(frames(t.info.duration)))" audioRole="\#(role)"/>"# + "\n"
        }
        var styleIndex = 0
        func title(_ text: String, lane: Int, start: Double, end: Double, size: Int, y: Int) -> String {
            styleIndex += 1
            let a = frames(start), d = max(frames(end) - a, 1)
            let name = text.count > 40 ? String(text.prefix(40)) + "…" : text
            var t = #"              <title ref="t1" lane="\#(lane)" offset="\#(time(a))" name="\#(xml(name))" start="0s" duration="\#(time(d))">"# + "\n"
            t += #"                <param name="Position" key="9999/999166631/999166633/1/100/101" value="0 \#(y)"/>"# + "\n"
            t += #"                <text><text-style ref="s\#(styleIndex)">\#(xml(text))</text-style></text>"# + "\n"
            t += #"                <text-style-def id="s\#(styleIndex)"><text-style font="Helvetica Neue" fontSize="\#(size)" fontColor="1 1 1 1" bold="1" alignment="center"/></text-style-def>"# + "\n"
            return t + "              </title>\n"
        }
        let lyricY = -(h / 2) + (o.videoShape == .landscape ? 260 : 520)
        for l in lines {
            let second = l.secondary?.trimmingCharacters(in: .whitespaces).nilIfEmpty
            let main = o.secondLines == .only ? (second ?? l.text) : l.text
            x += title(main, lane: 1, start: l.start, end: l.end, size: 72, y: lyricY)
            if o.secondLines == .below, let second {
                x += title(second, lane: 2, start: l.start, end: l.end, size: 52, y: lyricY - 110)
            }
        }
        // Section markers, so verses and choruses are easy to find while cutting.
        for (name, start) in sectionStarts(project) {
            x += #"              <marker start="\#(time(frames(start)))" duration="\#(time(1))" value="\#(xml(songPart(name)))"/>"# + "\n"
        }
        x += "            </gap>\n          </spine>\n        </sequence>\n      </project>\n    </event>\n  </library>\n</fcpxml>\n"
        return x
    }

    static func frames(_ seconds: Double) -> Int { Int((max(seconds, 0) * Double(fps)).rounded()) }
    /// A frame count as an FCPXML rational time, e.g. `300/3000s` for 3 frames at 30 fps.
    static func time(_ frames: Int) -> String { frames == 0 ? "0s" : "\(frames * 100)/\(fps * 100)s" }

    struct AudioInfo { var duration: Double; var sampleRate: Int; var channels: Int }
    static func audioInfo(_ url: URL) -> AudioInfo {
        guard let f = try? AVAudioFile(forReading: url) else { return AudioInfo(duration: 0, sampleRate: 48000, channels: 2) }
        let fmt = f.fileFormat
        return AudioInfo(duration: Double(f.length) / fmt.sampleRate, sampleRate: Int(fmt.sampleRate), channels: Int(fmt.channelCount))
    }

    /// Each section's name and when its first sung line starts.
    static func sectionStarts(_ project: SongProject) -> [(String, Double)] {
        var out: [(String, Double)] = []
        var pending: String?
        for l in project.lines {
            if l.kind == .section { pending = l.text }
            else if let p = pending { out.append((p, l.start)); pending = nil }
        }
        return out
    }
}
