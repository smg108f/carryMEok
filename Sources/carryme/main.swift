import CarryCore
import Foundation

let usage = """
carryme – transcribe sung vocals on-device and export timed lyrics

USAGE:
  carryme <audio-file> [--lyrics <file>] [--engine apple|whisper] [--model <variant>] [--locale <tag>] [--out <dir>] [--no-vocabulary] [--words]

  --lyrics <file>    lyrics hint (plain text or Markdown; [section] markers and --- front matter OK)
  --locale <tag>     language, e.g. en-US (default: the hint's media-language, else the Mac's)
  --out <dir>        write .srt .vtt .lrc .txt .md .rtf .docx and .carryme here (default: print lines only)
  --engine <name>    apple (default), whisper or omnilingual
  --model <variant>  Whisper model: tiny, base, small (default), large-v3-v20240930_626MB, large-v3-v20240930_turbo
  --no-vocabulary    don't steer the recognizer with the lyrics' words
  --words            also print every recognized word with its time
  --key              find the song's key and the vocal range instead (add --backing <file> for the instrumental)
  --languages        list the languages each engine supports on this Mac
  --languages-csv    the same as CSV with an expected-accuracy column (see docs/localization-support.csv)
"""

var args = Array(CommandLine.arguments.dropFirst())
@MainActor func take(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...(i + 1)); return v
}
@MainActor func flag(_ f: String) -> Bool { if let i = args.firstIndex(of: f) { args.remove(at: i); return true }; return false }

if args.isEmpty || flag("-h") || flag("--help") { print(usage); exit(0) }
if flag("--languages-csv") {
    print(await LanguageReport.csv(date: Date()), terminator: "")
    exit(0)
}
if flag("--languages") {
    print("Apple:")
    for l in await LanguageOption.available() { print("  " + l.label, l.isInstalled ? "· installed" : "") }
    print("WhisperKit:")
    for l in WhisperEngine.languages { print("  " + l.label) }
    exit(0)
}
if flag("--key") {
    let backing = take("--backing").map { URL(fileURLWithPath: $0) }
    guard let path = args.first else { print(usage); exit(64) }
    let started = Date()
    let a = try await KeyDetector.analyze(vocals: URL(fileURLWithPath: path), backing: backing)
    print("song key:", a.songKey?.description ?? "none detected", a.alternative.map { "(or \($0))" } ?? "", String(format: "confidence %.2f", a.confidence))
    print("vocal key:", a.vocalKey?.description ?? "?")
    if let r = a.range { print("vocal range:", r.description, "·", r.spanDescription, "·", r.fittingVoiceTypes.joined(separator: ", ")) }
    print(String(format: "%.1fs", Date().timeIntervalSince(started)))
    exit(0)
}
let lyricsPath = take("--lyrics")
let localeTag = take("--locale")
let outDir = take("--out")
let noVocab = flag("--no-vocabulary")
let printWords = flag("--words")
let engineName = take("--engine") ?? "apple"
let modelName = take("--model") ?? WhisperModel.defaultVariant
guard let audioPath = args.first else { print(usage); exit(64) }
let audio = URL(fileURLWithPath: audioPath)
let hintText = try lyricsPath.map { try String(contentsOfFile: $0, encoding: .utf8) } ?? ""

let started = Date()
var settings = Pipeline.Settings()
guard let engine = Engine(rawValue: engineName) else { print("unknown engine \(engineName); use apple, whisper or omnilingual"); exit(64) }
settings.engine = engine
settings.language = localeTag ?? ""
settings.whisperModel = WhisperModel.named(modelName)
settings.useLyricsAsHint = !noVocab
let (project, report) = try await Pipeline.run(audio: audio, hintText: hintText, settings: settings) { p in
    if case .downloadingModel(let f) = p { FileHandle.standardError.write(Data("downloading speech model \(Int(f * 100))%\r".utf8)) }
}
let elapsed = Date().timeIntervalSince(started)

if printWords {
    for w in project.recognized { print(TimeFormat.clock(w.start), TimeFormat.clock(w.end), w.text) }
    print("")
}
for line in project.lines {
    switch line.kind {
    case .section: print("            [\(line.text)]")
    case .lyric, .extra:
        if line.stanzaBreakBefore { print("") }
        let flag = line.kind == .extra ? "+" : (line.isUnheard ? "?" : (line.heardRatio < 0.5 ? "~" : " "))
        print("\(TimeFormat.clock(line.start))–\(TimeFormat.clock(line.end)) \(flag) \(line.text)")
    }
}
print("")
print("legend: + sung but not in lyrics, ? not heard (time guessed), ~ under half the words heard")
print(String(format: "%@ · %.1fs of audio in %.1fs · locale %@ · %@", report?.description ?? "no lyrics hint", project.duration, elapsed, project.localeIdentifier, engine.title))

if let outDir {
    let dir = URL(fileURLWithPath: outDir, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let base = audio.deletingPathExtension().lastPathComponent
    var options = ExportOptions()
    for format in ExportFormat.allCases {
        let toWrite = format == .project ? project.relativized(to: dir) : project
        let url = dir.appendingPathComponent(base).appendingPathExtension(format.fileExtension)
        try Exporter.data(for: toWrite, format: format, options: options).write(to: url)
    }
    options.lrcWordTimes = true
    try Exporter.data(for: project, format: .lrc, options: options)
        .write(to: dir.appendingPathComponent(base + ".words").appendingPathExtension("lrc"))
    print("wrote exports to \(dir.path)")
}
