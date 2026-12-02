import AppKit
import CarryCore
import Foundation
import Observation
import UniformTypeIdentifiers

extension UTType {
    static let carryMEokProject = UTType(exportedAs: "io.github.carrymeok.project", conformingTo: .json)
}

@MainActor @Observable
final class AppModel {
    enum Status: Equatable {
        case idle
        case working(String, Double?)
        case failed(String)
    }

    var audioURL: URL?
    var backingURL: URL?
    var hintText = ""
    /// A second lyrics text (transliteration or translation) to pair with the lines.
    var secondText = ""
    /// Which lines to show while playing: the original, the second line, or both. Remembered.
    var lineDisplay: LineDisplay = LineDisplay(rawValue: UserDefaults.standard.string(forKey: "lineDisplay") ?? "") ?? .both {
        didSet { UserDefaults.standard.set(lineDisplay.rawValue, forKey: "lineDisplay") }
    }
    /// The speech engine; remembered between launches.
    var engine: Engine = Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .apple {
        didSet { UserDefaults.standard.set(engine.rawValue, forKey: "engine") }
    }
    var appleLanguage = UserDefaults.standard.string(forKey: "appleLanguage") ?? "" {
        didSet { UserDefaults.standard.set(appleLanguage, forKey: "appleLanguage") }
    }
    var whisperLanguage = UserDefaults.standard.string(forKey: "whisperLanguage") ?? "" {
        didSet { UserDefaults.standard.set(whisperLanguage, forKey: "whisperLanguage") }
    }
    var omnilingualLanguage = UserDefaults.standard.string(forKey: "omnilingualLanguage") ?? "" {
        didSet { UserDefaults.standard.set(omnilingualLanguage, forKey: "omnilingualLanguage") }
    }
    var whisperModel = UserDefaults.standard.string(forKey: "whisperModel") ?? WhisperModel.defaultVariant {
        didSet { UserDefaults.standard.set(whisperModel, forKey: "whisperModel") }
    }
    /// Bumped after a Whisper model downloads so the model menu refreshes its "downloaded" marks.
    var whisperDownloadsChanged = 0

    /// The language chosen for the current engine. Empty means Automatic.
    var localeTag: String {
        get {
            switch engine {
            case .apple: appleLanguage
            case .whisper: whisperLanguage
            case .omnilingual: omnilingualLanguage
            }
        }
        set {
            switch engine {
            case .apple: appleLanguage = newValue
            case .whisper: whisperLanguage = newValue
            case .omnilingual: omnilingualLanguage = newValue
            }
        }
    }
    var project: SongProject?
    var projectURL: URL?
    var status: Status = .idle
    var report: String?
    var selection: SongLine.ID?
    var followPlayback = true
    var exportOptions = ExportOptions()
    var waveform: [Float] = []
    var isDirty = false
    var languages: [LanguageOption] = []

    let player = Player()

    /// Undo history for the lines (⌘Z / ⇧⌘Z).
    private(set) var history = EditHistory<[SongLine]>()

    var title: String {
        project?.title ?? audioURL?.deletingPathExtension().lastPathComponent ?? "carryMEok"
    }

    var isWorking: Bool { if case .working = status { true } else { false } }

    /// What "Automatic" means right now, e.g. `English (en-US)` or `Detect from the audio`.
    var automaticLanguageLabel: String {
        let hint = LyricsHint(parsing: hintText)
        switch engine {
        case .apple:
            return LanguageOption.label(for: Transcriber.locale(for: hint).identifier(.bcp47))
        case .whisper:
            if let tag = hint.languageTag, let code = WhisperEngine.whisperCode(for: tag) { return LanguageOption.label(for: code) }
            return "Detect from the audio"
        case .omnilingual:
            if let tag = hint.languageTag { return LanguageOption.label(for: tag) }
            return "Any (it hears every language)"
        }
    }

    /// Languages for the current engine.
    var currentLanguages: [LanguageOption] {
        switch engine {
        case .apple: languages
        case .whisper: WhisperEngine.languages
        case .omnilingual: OmnilingualEngine.languages
        }
    }

    func loadLanguages() async {
        if languages.isEmpty { languages = await LanguageOption.available() }
    }

    // MARK: Files

    /// `CarryMEok [audio] [lyrics.md] [project.carryme] [--backing track] [--transcribe]`: open files
    /// on launch, handy from Terminal and for scripted testing.
    func applyLaunchArguments(_ args: [String]) {
        var rest = Array(args.dropFirst())
        if let i = rest.firstIndex(of: "--backing"), i + 1 < rest.count {
            setBacking(URL(fileURLWithPath: rest[i + 1]))
            rest.removeSubrange(i...(i + 1))
        }
        let files = rest.filter { !$0.hasPrefix("-") }.map { URL(fileURLWithPath: $0) }
        guard !files.isEmpty else { return }
        open(files)
        if args.contains("--transcribe"), audioURL != nil { transcribe() }
    }

    func chooseAudio() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.message = "Choose a vocals track (WAV, AIFF, MP3, M4A…)"
        if panel.runModal() == .OK, let url = panel.url { setAudio(url) }
    }

    func setAudio(_ url: URL) {
        audioURL = url
        do { try player.load(url) } catch { status = .failed("Couldn't open the audio: \(error.localizedDescription)") }
        waveform = []
        Task { waveform = await Waveform.envelope(of: url) }
        analyzeKey()
    }

    // MARK: Key and range

    /// The song's key and the vocal range, found when the audio is loaded.
    var keyAnalysis: KeyAnalysis?
    var isAnalyzingKey = false
    @ObservationIgnored private var keyTask: Task<Void, Never>?

    func analyzeKey() {
        keyTask?.cancel()
        keyAnalysis = nil
        guard let audioURL else { return }
        isAnalyzingKey = true
        let backing = backingURL
        keyTask = Task {
            let result = try? await KeyDetector.analyze(vocals: audioURL, backing: backing)
            guard !Task.isCancelled else { return }
            keyAnalysis = result
            isAnalyzingKey = false
        }
    }

    func chooseBacking() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.message = "Choose a backing track (the instrumental) to play along with the vocals"
        if let audioURL { panel.directoryURL = audioURL.deletingLastPathComponent() }
        if panel.runModal() == .OK, let url = panel.url { setBacking(url) }
    }

    func setBacking(_ url: URL?) {
        do {
            if let url { try player.loadBacking(url) } else { player.unloadBacking() }
            backingURL = url
            project?.backingPath = url?.path
            analyzeKey()
        } catch {
            status = .failed("Couldn't open the backing track: \(error.localizedDescription)")
        }
    }

    func chooseLyrics() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText, .text]
        panel.message = "Choose a lyrics file (plain text or Markdown)"
        if panel.runModal() == .OK, let url = panel.url { loadLyrics(url) }
    }

    func loadLyrics(_ url: URL) {
        do { hintText = try String(contentsOf: url, encoding: .utf8) }
        catch { status = .failed("Couldn't read the lyrics: \(error.localizedDescription)") }
    }

    /// Handle files dropped on the window: audio, lyrics, or a saved project. When two audio files
    /// are dropped together, the first is the vocals and the second the backing track.
    func open(_ urls: [URL]) {
        var audioInThisDrop = 0
        for url in urls {
            let type = UTType(filenameExtension: url.pathExtension)
            if url.pathExtension == "carryme" { openProject(url) }
            else if Importer.isTimedLyrics(url) { importTimedLyrics(url) }
            else if type?.conforms(to: .audio) == true {
                if audioInThisDrop == 0 { setAudio(url) } else { setBacking(url) }
                audioInThisDrop += 1
            }
            else if type?.conforms(to: .text) == true || url.pathExtension == "md" { loadLyrics(url) }
        }
    }

    func importTimedLyricsPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Importer.fileExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = "Import timed lyrics (LRC, SRT, WebVTT or TTML) to check and edit against the audio"
        if let audioURL { panel.directoryURL = audioURL.deletingLastPathComponent() }
        if panel.runModal() == .OK, let url = panel.url { importTimedLyrics(url) }
    }

    /// Load timed lyrics made elsewhere into the editor. Undoable when it replaces existing lines.
    func importTimedLyrics(_ url: URL) {
        do {
            let result = try Importer.load(url)
            if project != nil {
                checkpoint("Import")
                project!.lines = result.lines
            } else {
                project = SongProject(title: result.title ?? url.deletingPathExtension().lastPathComponent,
                                      audioPath: audioURL?.path,
                                      localeIdentifier: localeTag, lyricsHint: "",
                                      lines: result.lines, duration: player.duration)
                project?.backingPath = backingURL?.path
                history.clear()
            }
            if hintText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                hintText = Importer.plainLyrics(result.lines)
            }
            let count = result.lines.filter { $0.kind != .section }.count
            report = "Imported \(count) timed lines from \(url.lastPathComponent)."
            status = .idle
            selection = nil
            isDirty = true
        } catch {
            status = .failed("Couldn't import \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.carryMEokProject, .json]
        if panel.runModal() == .OK, let url = panel.url { openProject(url) }
    }

    func openProject(_ url: URL) {
        do {
            let p = try Exporter.loadProject(Data(contentsOf: url))
            project = p
            history.clear()
            projectURL = url
            hintText = p.lyricsHint
            secondText = p.secondLyrics ?? ""
            engine = p.engine ?? .apple
            localeTag = p.localeIdentifier
            if let m = p.whisperModel { whisperModel = m }
            report = nil
            isDirty = false
            if let audio = p.audioURL(relativeTo: url.deletingLastPathComponent()),
               FileManager.default.fileExists(atPath: audio.path) {
                setAudio(audio)
            } else {
                status = .failed("Opened the project, but couldn't find its audio file. Choose it again with “Choose Audio…”.")
            }
            let backing = p.backingURL(relativeTo: url.deletingLastPathComponent())
            setBacking(backing.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil })
        } catch {
            status = .failed("Couldn't open the project: \(error.localizedDescription)")
        }
    }

    func saveProject(as saveAs: Bool = false) {
        guard var p = project else { return }
        var url = projectURL
        if saveAs || url == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.carryMEokProject]
            panel.nameFieldStringValue = p.title + ".carryme"
            if let audioURL { panel.directoryURL = audioURL.deletingLastPathComponent() }
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
        }
        guard let url else { return }
        p.lyricsHint = hintText
        p.secondLyrics = secondText.isEmpty ? nil : secondText
        if let audioURL { p.audioPath = audioURL.path }
        p.backingPath = backingURL?.path
        p = p.relativized(to: url.deletingLastPathComponent())
        do {
            try Exporter.projectJSON(p).write(to: url, options: .atomic)
            projectURL = url
            isDirty = false
        } catch {
            status = .failed("Couldn't save: \(error.localizedDescription)")
        }
    }

    /// Issues found by the distributor check, shown in a sheet before a TTML export (or on request).
    var lyricsCheck: LyricsCheckSheet?

    struct LyricsCheckSheet: Identifiable {
        let id = UUID()
        var issues: [LyricsCheck.Issue]
        /// True when the sheet was opened by exporting TTML, so it offers to export anyway.
        var forExport: Bool
    }

    /// Check the lines for common distributor rejection reasons.
    func checkLyrics(forExport: Bool = false) {
        guard let project else { return }
        let issues = LyricsCheck.run(project, options: exportOptions)
        if forExport, issues.isEmpty { return export(.ttml, checked: true) }
        lyricsCheck = LyricsCheckSheet(issues: issues, forExport: forExport)
    }

    func select(lineID: UUID) {
        guard let line = project?.lines.first(where: { $0.id == lineID }) else { return }
        selection = lineID
        player.seek(to: max(line.start - 0.25, 0))
    }

    func export(_ format: ExportFormat, checked: Bool = false) {
        guard let project else { return }
        if format == .ttml, !checked { return checkLyrics(forExport: true) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = project.title + "." + format.fileExtension
        if let t = UTType(filenameExtension: format.fileExtension) { panel.allowedContentTypes = [t] }
        if let dir = projectURL?.deletingLastPathComponent() ?? audioURL?.deletingLastPathComponent() { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var toWrite = project
        toWrite.lyricsHint = hintText
        if format == .fcpxml {
            // The timeline points at the audio files where they are now.
            toWrite.audioPath = audioURL?.path
            toWrite.backingPath = backingURL?.path
        }
        if format == .project {
            if let audioURL { toWrite.audioPath = audioURL.path }
            toWrite.backingPath = backingURL?.path
            toWrite = toWrite.relativized(to: url.deletingLastPathComponent())
        }
        do {
            try Exporter.data(for: toWrite, format: format, options: exportOptions).write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            status = .failed("Couldn't export: \(error.localizedDescription)")
        }
    }

    // MARK: Transcription

    func transcribe() {
        guard let audioURL, !isWorking else { return }
        player.pause()
        status = .working("Preparing on-device speech model…", nil)
        let hint = hintText
        var settings = Pipeline.Settings()
        settings.engine = engine
        settings.language = localeTag
        settings.whisperModel = WhisperModel.named(whisperModel)
        Task {
            do {
                var (p, rep) = try await Pipeline.run(audio: audioURL, hintText: hint, settings: settings) { progress in
                    Task { @MainActor in self.show(progress) }
                }
                p.backingPath = backingURL?.path
                if let old = project?.lines { p.lines = SecondLines.carryOver(from: old, to: p.lines) }
                p.secondLyrics = secondText.isEmpty ? nil : secondText
                project = p
                history.clear()
                report = rep?.description ?? "No lyrics hint: lines come straight from what was heard."
                status = .idle
                selection = nil
                isDirty = true
                // A model may have just been downloaded.
                if settings.engine == .apple { languages = await LanguageOption.available() } else { whisperDownloadsChanged += 1 }
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    /// Line up the stored transcript with an edited hint, without listening to the audio again.
    func realign() {
        guard var p = project, !p.recognized.isEmpty else { return }
        let hint = LyricsHint(parsing: hintText)
        p.lyricsHint = hintText
        if hint.isEmpty {
            p.lines = Aligner.linesFromTranscript(p.recognized)
            report = "No lyrics hint: lines come straight from what was heard."
        } else {
            let (lines, rep) = Aligner.align(hint: hint, recognized: p.recognized, duration: p.duration)
            p.lines = SecondLines.carryOver(from: p.lines, to: lines)
            report = rep.description
        }
        checkpoint("Re-align")
        project = p
        isDirty = true
    }

    private func show(_ progress: Transcriber.Progress) {
        guard isWorking else { return }
        switch progress {
        case .preparingModel: status = .working("Preparing the speech model…", nil)
        case .downloadingModel(let f):
            switch engine {
            case .apple: status = .working("Downloading Apple's speech model (one time)…", f)
            case .whisper: status = .working("Downloading the Whisper \(WhisperModel.named(whisperModel).title) model (one time)…", f)
            case .omnilingual: status = .working("Downloading the Omnilingual ASR model, \(OmnilingualEngine.approximateSize) (one time)…", f)
            }
        case .transcribing(let f): status = .working("Listening…", f)
        }
    }

    // MARK: Playback helpers

    /// Index into `project.lines` of the line being sung at time `t`.
    func lineIndex(at t: Double) -> Int? {
        guard let lines = project?.lines else { return nil }
        var found: Int?
        for (i, l) in lines.enumerated() where l.kind != .section {
            if l.start <= t + 0.01 { found = i } else { break }
        }
        // Don't keep a line lit through a long instrumental gap.
        if let f = found, t > lines[f].end + 2.5 { return nil }
        return found
    }

    var selectedIndex: Int? {
        guard let selection else { return nil }
        return project?.lines.firstIndex { $0.id == selection }
    }

    func play(line id: SongLine.ID) {
        guard let line = project?.lines.first(where: { $0.id == id }) else { return }
        player.seek(to: max(line.start - 0.25, 0))
        player.play()
    }

    // MARK: A–B loop

    /// The stretch a line covers when looped: a quarter second of lead-in, a little after.
    private func loopSpan(_ line: SongLine) -> ClosedRange<Double> {
        max(line.start - 0.25, 0)...min(max(line.end + 0.3, line.start + 0.5), max(player.duration, line.end))
    }

    /// Loop one line, and start playing it.
    func loopLine(_ id: SongLine.ID) {
        guard let line = project?.lines.first(where: { $0.id == id && $0.kind != .section }) else { return }
        player.loop = loopSpan(line)
        player.seek(to: player.loop!.lowerBound)
        if !player.isPlaying { player.play() }
    }

    /// Grow (or start) the loop so it covers this line too, for looping several lines.
    func extendLoop(to id: SongLine.ID) {
        guard let line = project?.lines.first(where: { $0.id == id && $0.kind != .section }) else { return }
        let span = loopSpan(line)
        guard let loop = player.loop else { return loopLine(id) }
        player.loop = min(loop.lowerBound, span.lowerBound)...max(loop.upperBound, span.upperBound)
    }

    /// Loop the selected line (or the one playing), or stop looping if a loop is set.
    func toggleLoop() {
        if player.loop != nil { player.loop = nil; return }
        let i = selectedIndex ?? lineIndex(at: player.currentTime)
        if let i, let line = project?.lines[i] { loopLine(line.id) }
        else if player.duration > 0 {
            // No lines yet: loop the next 10 seconds.
            player.setLoop(start: player.currentTime, end: player.currentTime + 10)
        }
    }

    // MARK: Undo

    /// Remember the lines as they are, before an edit. Same-key edits in quick succession
    /// (typing in one line, repeated nudges) undo as one step.
    func checkpoint(_ name: String, key: String? = nil) {
        guard let lines = project?.lines else { return }
        history.record(lines, name: name, key: key)
    }

    /// The lyrics hint box keeps its own text undo; ⌘Z there should undo typing, not line edits.
    private var hintEditor: NSTextView? {
        guard let tv = NSApp.keyWindow?.firstResponder as? NSTextView, !tv.isFieldEditor else { return nil }
        return tv
    }

    func undo() {
        if let tv = hintEditor { tv.undoManager?.undo(); return }
        guard let lines = project?.lines, let previous = history.undo(lines) else { return }
        project?.lines = previous
        isDirty = true
    }

    func redo() {
        if let tv = hintEditor { tv.undoManager?.redo(); return }
        guard let lines = project?.lines, let next = history.redo(lines) else { return }
        project?.lines = next
        isDirty = true
    }

    // MARK: Editing

    /// Change one line, as an undoable step.
    func update(_ id: SongLine.ID, name: String = "Edit", key: String? = nil, _ change: (inout SongLine) -> Void) {
        guard project?.lines.contains(where: { $0.id == id }) == true else { return }
        checkpoint(name, key: key)
        mutate(id, change)
    }

    private func mutate(_ id: SongLine.ID, _ change: (inout SongLine) -> Void) {
        guard let i = project?.lines.firstIndex(where: { $0.id == id }) else { return }
        change(&project!.lines[i])
        isDirty = true
    }

    func editText(_ id: SongLine.ID, _ text: String) {
        update(id, name: "Typing", key: "text:\(id)") { $0.setText(text) }
    }

    // MARK: Second lines (transliteration or translation)

    /// True when the lines have second lines, or a second text is waiting to be paired.
    var hasSecondLines: Bool {
        !secondText.isEmpty || project?.lines.contains { $0.secondary != nil } == true
    }

    func editSecondary(_ id: SongLine.ID, _ text: String) {
        update(id, name: "Typing", key: "second:\(id)") { $0.secondary = text.isEmpty ? nil : text }
    }

    private func setLines(_ lines: [SongLine], name: String) {
        guard project != nil else { return }
        checkpoint(name)
        project!.lines = lines
        project!.secondLyrics = secondText.isEmpty ? nil : secondText
        isDirty = true
    }

    /// Pair the second text with the lines by verse and row.
    func pairSecondLinesByRows() {
        guard let lines = project?.lines, !secondText.isEmpty else { return }
        let (paired, exact) = SecondLines.pairByStructure(lines, with: secondText)
        setLines(paired, name: "Pair Second Lines")
        report = exact ? "Second lines paired row by row."
            : "The second text has a different number of verses or rows, so some rows were paired by position. Check them, or try Pair by Audio."
    }

    /// Time the second text against what was heard, then pair by time.
    func pairSecondLinesByAudio() {
        guard let p = project, !secondText.isEmpty else { return }
        guard let result = SecondLines.pairByAudio(p.lines, with: secondText, recognized: p.recognized,
                                                   duration: max(p.duration, player.duration)) else {
            report = "Pair by Audio needs a transcription first."
            return
        }
        let (paired, share) = result
        setLines(paired, name: "Pair Second Lines")
        let pct = Int((share * 100).rounded())
        report = "Second lines paired by audio (\(pct)% of their words matched what was heard)."
            + (share < 0.4 ? " That's low, so Pair by Rows may work better." : "")
    }

    func chooseSecondLines() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text] + (["md"] + Importer.fileExtensions).compactMap { UTType(filenameExtension: $0) }
        panel.message = "Choose a transliteration or translation: plain text, or timed lyrics (LRC, SRT, VTT, TTML)"
        if let audioURL { panel.directoryURL = audioURL.deletingLastPathComponent() }
        if panel.runModal() == .OK, let url = panel.url { loadSecondLines(url) }
    }

    /// Load second lines from a file. Timed files pair by time; plain text pairs by rows.
    func loadSecondLines(_ url: URL) {
        do {
            if Importer.isTimedLyrics(url) {
                let result = try Importer.load(url)
                secondText = Importer.plainLyrics(result.lines)
                guard let lines = project?.lines else { return }
                let pieces = result.lines.filter { $0.kind != .section }.map { (text: $0.text, start: $0.start, end: $0.end) }
                setLines(SecondLines.pairByTime(lines, with: pieces), name: "Load Second Lines")
                report = "Second lines from \(url.lastPathComponent) paired by time."
            } else {
                secondText = try String(contentsOf: url, encoding: .utf8)
                pairSecondLinesByRows()
            }
        } catch {
            status = .failed("Couldn't read \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    func clearSecondLines() {
        secondText = ""
        guard var lines = project?.lines, lines.contains(where: { $0.secondary != nil }) else { return }
        for i in lines.indices { lines[i].secondary = nil }
        setLines(lines, name: "Clear Second Lines")
    }

    /// Move the second lines from this row on down or up one row, to fix an off-by-one pairing.
    func shiftSecondLines(from id: SongLine.ID, by step: Int) {
        guard let lines = project?.lines, let i = lines.firstIndex(where: { $0.id == id }) else { return }
        setLines(SecondLines.shift(lines, from: i, by: step), name: "Move Second Lines")
    }

    /// Set the selected line's start to the playhead and move to the next line. Handy for
    /// tapping along while the song plays.
    func stampSelected() {
        guard let i = selectedIndex ?? lineIndex(at: player.currentTime), let lines = project?.lines else { return }
        let t = player.currentTime
        let id = lines[i].id
        checkpoint("Tap Along")
        mutate(id) { l in
            if l.kind == .section { l.start = t; l.end = t }
            else { l.retime(start: t, end: max(l.end, t + 0.3)) }
        }
        // Keep the previous line from overlapping.
        if let prev = lines[..<i].lastIndex(where: { $0.kind != .section }), lines[prev].end > t {
            mutate(lines[prev].id) { $0.retime(start: $0.start, end: max($0.start + 0.05, t - 0.02)) }
        }
        if let next = lines[(i + 1)...].firstIndex(where: { $0.kind != .section }) { selection = lines[next].id }
    }

    func nudge(_ id: SongLine.ID, by delta: Double) {
        update(id, name: "Move Line", key: "nudge:\(id)") { $0.shift(by: delta) }
    }

    func setStart(_ id: SongLine.ID, to t: Double) {
        update(id, name: "Change Start") { l in l.retime(start: t, end: max(l.end, t + 0.1)) }
    }

    func setEnd(_ id: SongLine.ID, to t: Double) {
        update(id, name: "Change End") { l in l.retime(start: min(l.start, t - 0.1), end: t) }
    }

    func delete(_ id: SongLine.ID) {
        checkpoint("Delete Line")
        project?.lines.removeAll { $0.id == id }
        isDirty = true
    }

    func insertLine(after id: SongLine.ID) {
        guard let i = project?.lines.firstIndex(where: { $0.id == id }) else { return }
        let ref = project!.lines[i]
        let t = ref.end
        let new = SongLine(kind: .lyric, text: "", start: t, end: t + 1, section: ref.section)
        checkpoint("Insert Line")
        project!.lines.insert(new, at: i + 1)
        selection = new.id
        isDirty = true
    }

    func mergeWithNext(_ id: SongLine.ID) {
        guard var lines = project?.lines, let i = lines.firstIndex(where: { $0.id == id }),
              let j = lines[(i + 1)...].firstIndex(where: { $0.kind != .section }) else { return }
        lines[i].text += " " + lines[j].text
        lines[i].words += lines[j].words
        lines[i].end = max(lines[i].end, lines[j].end)
        if lines[i].kind == .extra, lines[j].kind == .lyric { lines[i].kind = .lyric }
        lines.remove(at: j)
        checkpoint("Merge Lines")
        project?.lines = lines
        isDirty = true
    }

    /// Split a line so the words sung after the playhead become a new line.
    func splitAtPlayhead(_ id: SongLine.ID) {
        guard var lines = project?.lines, let i = lines.firstIndex(where: { $0.id == id }) else { return }
        let t = player.currentTime
        var line = lines[i]
        let cut = line.words.firstIndex { $0.start >= t } ?? max(line.words.count / 2, 1)
        guard cut > 0, cut < line.words.count else { return }
        var second = line
        second.id = UUID()
        second.words = Array(line.words[cut...])
        second.text = second.words.map(\.text).joined(separator: " ")
        second.start = second.words.first!.start
        second.stanzaBreakBefore = false
        line.words = Array(line.words[..<cut])
        line.text = line.words.map(\.text).joined(separator: " ")
        line.end = line.words.last!.end
        lines[i] = line
        lines.insert(second, at: i + 1)
        checkpoint("Split Line")
        project?.lines = lines
        isDirty = true
    }
}

/// Which lines the karaoke view shows while playing.
enum LineDisplay: String, CaseIterable, Identifiable {
    case both, original, second
    var id: String { rawValue }
    var title: String {
        switch self {
        case .both: "Both Lines"
        case .original: "Original Only"
        case .second: "Second Line Only"
        }
    }
    var next: LineDisplay {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}
