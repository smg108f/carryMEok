import CarryCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: AppModel
    @AppStorage(Brand.accentKey) var accentHex = ""

    var body: some View {
        NavigationSplitView {
            SetupPane(model: model, player: model.player)
                .navigationSplitViewColumnWidth(min: 280, ideal: 330, max: 480)
        } detail: {
            EditorPane(model: model)
        }
        .tint(Brand.accent(accentHex))
        .navigationTitle(model.title + (model.isDirty ? " — Edited" : ""))
        .toolbar { Toolbar(model: model) }
        .dropDestination(for: URL.self) { urls, _ in
            model.open(urls); return true
        }
        .sheet(item: $model.lyricsCheck) { sheet in
            LyricsCheckView(model: model, sheet: sheet)
        }
    }
}

/// The distributor check: likely rejection reasons, each linked to its line.
struct LyricsCheckView: View {
    let model: AppModel
    let sheet: AppModel.LyricsCheckSheet
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Check for Apple Music and distributors").font(.title3.bold())
            if sheet.issues.isEmpty {
                Label("Nothing found. These lyrics look ready to submit.", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            } else {
                let warnings = sheet.issues.filter { $0.severity == .warning }.count
                Text(warnings > 0
                     ? "\(warnings) thing\(warnings == 1 ? "" : "s") could get the lyrics sent back, plus \(sheet.issues.count - warnings) to consider. Click one to go to its line."
                     : "Nothing likely to be rejected, but \(sheet.issues.count) thing\(sheet.issues.count == 1 ? "" : "s") to consider. Click one to go to its line.")
                    .foregroundStyle(.secondary)
                List(sheet.issues) { issue in
                    Button {
                        if let id = issue.lineID { model.select(lineID: id); dismiss() }
                    } label: {
                        Label {
                            Text(issue.message).fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: issue.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle")
                                .foregroundStyle(issue.severity == .warning ? .orange : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .frame(minHeight: 260)
            }
            HStack {
                Spacer()
                if sheet.forExport {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Export Anyway…") {
                        dismiss()
                        DispatchQueue.main.async { model.export(.ttml, checked: true) }
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}

// MARK: - Left: audio, lyrics hint, transcribe

struct SetupPane: View {
    @Bindable var model: AppModel
    @Bindable var player: Player

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LogoView()
            GroupBox("Audio") {
                VStack(spacing: 6) {
                    TrackRow(icon: "music.mic", label: "Vocals", url: model.audioURL,
                             placeholder: "No vocals chosen", muted: $player.vocalsMuted,
                             choose: model.chooseAudio, clear: nil)
                    Divider()
                    TrackRow(icon: "pianokeys", label: "Backing", url: model.backingURL,
                             placeholder: "Optional backing track", muted: $player.backingMuted,
                             choose: model.chooseBacking, clear: { model.setBacking(nil) })
                }
                .padding(4)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    TextEditor(text: $model.hintText)
                        .font(.system(.body, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 120)
                        .overlay(alignment: .topLeading) {
                            if model.hintText.isEmpty {
                                Text("Optional: paste the lyrics here. Use [verse], [chorus]… markers and blank lines between verses. Without lyrics, lines come from what was heard.")
                                    .foregroundStyle(.tertiary).padding(6).allowsHitTesting(false)
                            }
                        }
                    HStack {
                        Menu("Load") {
                            Button("Lyrics as a Hint (Text or Markdown)…") { model.chooseLyrics() }
                            Button("Timed Lyrics to Edit (LRC, SRT, VTT, TTML)…") { model.importTimedLyricsPanel() }
                        }
                        .fixedSize()
                        Button("Clear") { model.hintText = "" }.disabled(model.hintText.isEmpty)
                        Spacer()
                        if model.project?.recognized.isEmpty == false {
                            Button("Re-align") { model.realign() }
                                .help("Line up the existing transcript with the edited lyrics, without listening again")
                        }
                    }
                }
                .padding(4)
            } label: {
                Text("Lyrics hint")
            }

            SecondLinesBox(model: model)

            GroupBox("Engine") {
                EnginePicker(model: model).padding(4)
            }

            GroupBox("Language") {
                LanguagePicker(model: model).padding(4)
            }

            Button {
                model.transcribe()
            } label: {
                Label(model.project == nil ? "Transcribe" : "Transcribe Again", systemImage: "text.badge.checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TealButtonStyle())
            .disabled(model.audioURL == nil || model.isWorking)
            .keyboardShortcut("r", modifiers: .command)

            StatusView(model: model)

            Spacer(minLength: 0)
            Text("Transcription runs entirely on this Mac. No audio is uploaded.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }
}

/// Apple's built-in recognizer or WhisperKit, and for Whisper, which model size.
struct EnginePicker: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Engine", selection: $model.engine) {
                ForEach(Engine.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .help("All run on this Mac. Apple is fast and built in. WhisperKit runs OpenAI's Whisper model locally; Omnilingual ASR runs Meta's open model for about 1,600 languages. Each downloads its model once, on first use.")
            if model.engine == .whisper {
                let _ = model.whisperDownloadsChanged // refresh the ✓ marks after a download
                Picker("Model", selection: $model.whisperModel) {
                    ForEach(WhisperModel.all) { m in
                        Text(m.label + (WhisperEngine.isDownloaded(m) ? "  ✓ downloaded" : "")).tag(m.variant)
                    }
                }
                .help("Bigger models are slower and usually more accurate. A model downloads the first time you use it.")
            }
            if model.engine == .omnilingual {
                let _ = model.whisperDownloadsChanged
                Text("Model: \(OmnilingualEngine.modelTitle) · \(OmnilingualEngine.approximateSize)"
                     + (OmnilingualEngine.isDownloaded ? "  ✓ downloaded" : ", downloads on first use"))
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Meta's CTC 300M model, which times each word from its own frames. Larger Omnilingual models (1B to 7B) have no Core ML version yet.")
            }
        }
    }
}

/// Every language the chosen engine supports, plus "Automatic".
struct LanguagePicker: View {
    @Bindable var model: AppModel

    var body: some View {
        let languages = model.currentLanguages
        let installed = model.engine == .apple ? languages.filter(\.isInstalled) : []
        let downloadable = model.engine == .apple ? languages.filter { !$0.isInstalled } : []
        let known = Set(languages.map(\.code))
        Picker("Language", selection: $model.localeTag) {
            Text("Automatic: \(model.automaticLanguageLabel)").tag("")
            // A language from a saved project that this Mac doesn't list, so the selection stays visible.
            if !model.localeTag.isEmpty, !known.contains(model.localeTag) {
                Text(LanguageOption.label(for: model.localeTag)).tag(model.localeTag)
            }
            if !installed.isEmpty {
                Section("On this Mac") {
                    ForEach(installed) { Text($0.label).tag($0.code) }
                }
            }
            if !downloadable.isEmpty {
                Section("Downloads on first use") {
                    ForEach(downloadable) { Text($0.label).tag($0.code) }
                }
            }
            if model.engine == .omnilingual {
                Section("Omnilingual languages (\(languages.count))") {
                    ForEach(languages) { Text($0.label).tag($0.code) }
                }
            }
            if model.engine == .whisper {
                Section("Whisper languages") {
                    ForEach(languages) { Text($0.label).tag($0.code) }
                }
            }
        }
        .labelsHidden()
        .help(languageHelp)
        .task { await model.loadLanguages() }
    }
}

extension LanguagePicker {
    var languageHelp: String {
        switch model.engine {
        case .apple: "Automatic uses the lyrics' media-language, or your Mac's language. Languages not on this Mac yet are downloaded by macOS the first time you use them."
        case .whisper: "Automatic uses the lyrics' media-language, or lets Whisper detect the language. One Whisper model covers all of these languages."
        case .omnilingual: "Omnilingual hears every listed language without being told which; the choice only labels the project and its exports. One model covers them all."
        }
    }
}

/// One audio track: its file, a mute toggle, and buttons to choose or remove it.
struct TrackRow: View {
    let icon: String
    let label: String
    let url: URL?
    let placeholder: String
    @Binding var muted: Bool
    let choose: () -> Void
    let clear: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18)
                .help(label)
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(url?.lastPathComponent ?? placeholder)
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(url == nil ? .tertiary : .primary)
            }
            Spacer(minLength: 4)
            Button { muted.toggle() } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(muted ? Color.red : Color.secondary)
                    .frame(width: 20)
            }
            .buttonStyle(.borderless)
            .disabled(url == nil)
            .help(muted ? "Unmute \(label.lowercased())" : "Mute \(label.lowercased()) (it keeps playing silently, in sync)")
            if let clear, url != nil {
                Button(action: clear) { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.borderless).help("Remove the \(label.lowercased()) track")
            }
            Button("Choose…", action: choose)
        }
    }
}

struct StatusView: View {
    let model: AppModel
    var body: some View {
        switch model.status {
        case .idle:
            if let report = model.report {
                Text(report).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
        case let .working(message, fraction):
            VStack(alignment: .leading) {
                Text(message).font(.callout)
                if let fraction { ProgressView(value: fraction) } else { ProgressView().progressViewStyle(.linear) }
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange).textSelection(.enabled)
        }
    }
}

// MARK: - Right: karaoke preview, transport, timeline, editable lines

struct EditorPane: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            KaraokeView(model: model)
                .frame(height: 170)
            Divider()
            TransportBar(model: model, player: model.player)
            TimelineView(model: model, player: model.player)
                .frame(height: 54)
                .padding(.horizontal)
                .padding(.bottom, 6)
            Divider()
            if model.project == nil {
                ContentUnavailableView("No lines yet",
                                       systemImage: "music.mic",
                                       description: Text("Choose a vocals track, optionally add the lyrics, then press Transcribe.\nYou can also drop files on this window."))
                    .frame(maxHeight: .infinity)
            } else {
                LinesList(model: model, player: model.player)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) { model.player.toggle(); return .handled }
    }
}

/// The current line, big, with each word lighting up as it is sung.
struct KaraokeView: View {
    let model: AppModel

    var body: some View {
        let t = model.player.currentTime
        let lines = model.project?.lines ?? []
        let idx = model.lineIndex(at: t)
        let sung = lines.indices.filter { lines[$0].kind != .section }
        let pos = idx.flatMap { sung.firstIndex(of: $0) }
        let prev = pos.flatMap { $0 > 0 ? lines[sung[$0 - 1]] : nil }
        let next: SongLine? = {
            if let pos { return pos + 1 < sung.count ? lines[sung[pos + 1]] : nil }
            return sung.first { lines[$0].start > t }.map { lines[$0] }
        }()

        let mode = model.lineDisplay
        VStack(spacing: 6) {
            Text(prev.map { shown($0, mode) } ?? " ").font(.title3).foregroundStyle(.tertiary).lineLimit(1)
            if let dots = Countdown.dots(lines, at: t) {
                CountdownDots(count: dots)
            } else if let idx {
                let line = lines[idx]
                let second = line.secondary.flatMap { $0.isEmpty ? nil : $0 }
                if mode == .second, let second {
                    spreadText(second, line: line, t: t).font(.system(size: 30, weight: .semibold)).lineLimit(2)
                        .multilineTextAlignment(.center)
                } else {
                    wordsText(line, t: t).font(.system(size: mode == .both && second != nil ? 26 : 30, weight: .semibold))
                        .lineLimit(2).multilineTextAlignment(.center)
                    if mode == .both, let second {
                        spreadText(second, line: line, t: t).font(.system(size: 19)).lineLimit(1)
                            .multilineTextAlignment(.center)
                    }
                }
            } else {
                Text(lines.isEmpty ? " " : "♪").font(.system(size: 30)).foregroundStyle(.secondary)
            }
            Text(next.map { shown($0, mode) } ?? " ").font(.title3).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background.secondary)
    }

    /// The text of a neighbouring line in the chosen display mode.
    func shown(_ line: SongLine, _ mode: LineDisplay) -> String {
        guard let s = line.secondary, !s.isEmpty else { return line.text }
        switch mode {
        case .original: return line.text
        case .second: return s
        case .both: return "\(line.text)  ·  \(s)"
        }
    }

    /// A second line lit up word by word as the line goes by. It has no word times of its own,
    /// so its words are spread over the line by length. Right-to-left text stays in logical order
    /// and the text system lays it out right to left.
    func spreadText(_ text: String, line: SongLine, t: Double) -> Text {
        let words = text.split(separator: " ").map(String.init)
        let progress = line.end > line.start ? (t - line.start) / (line.end - line.start) : 1
        let total = Double(words.reduce(0) { $0 + $1.count + 1 })
        var done = 0.0
        var result = AttributedString()
        for (i, w) in words.enumerated() {
            let lit = done / max(total, 1) <= progress
            done += Double(w.count + 1)
            var piece = AttributedString(w)
            piece.foregroundColor = lit ? Brand.pink : Color.primary.opacity(0.55)
            result += piece
            if i + 1 < words.count { result += AttributedString(" ") }
        }
        return Text(result)
    }

    func wordsText(_ line: SongLine, t: Double) -> Text {
        guard !line.words.isEmpty else { return Text(line.text) }
        var result = AttributedString()
        for (i, w) in line.words.enumerated() {
            let sungAlready = w.start <= t
            var piece = AttributedString(w.text)
            piece.foregroundColor = sungAlready ? Brand.pink : Color.primary.opacity(0.55)
            if sungAlready && t < w.end { piece.underlineStyle = .single }
            result += piece
            if i + 1 < line.words.count { result += AttributedString(" ") }
        }
        return Text(result)
    }
}

/// Three dots that go out one by one in the last seconds before a line that follows a long
/// instrumental gap.
struct CountdownDots: View {
    let count: Int
    var body: some View {
        HStack(spacing: 18) {
            ForEach(0..<Countdown.dotCount, id: \.self) { i in
                Circle()
                    .fill(i < count ? Brand.pink : Color.primary.opacity(0.12))
                    .frame(width: 22, height: 22)
            }
        }
        .frame(height: 40)
        .animation(.easeOut(duration: 0.2), value: count)
        .accessibilityLabel("\(count)")
        .help("Get ready: the next line comes in when the last dot goes out")
    }
}

struct TransportBar: View {
    let model: AppModel
    @Bindable var player: Player

    var body: some View {
        HStack(spacing: 12) {
            Button { player.skip(-5) } label: { Image(systemName: "gobackward.5") }
                .buttonStyle(.borderless).help("Back 5 seconds (⌘←)")
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 18)
            }
            .buttonStyle(.borderless).help("Play / Pause (Space)")
            Button { player.skip(5) } label: { Image(systemName: "goforward.5") }
                .buttonStyle(.borderless).help("Forward 5 seconds (⌘→)")
            Text(TimeFormat.clock(player.currentTime)).monospacedDigit().frame(width: 70, alignment: .leading)
            Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
                   in: 0...max(player.duration, 0.1))
            Text(TimeFormat.clock(player.duration)).monospacedDigit().foregroundStyle(.secondary)
            SpeedControl(player: player)
            KeyControl(model: model, player: player)
            LoopButton(model: model, player: player)
            Toggle(isOn: $player.vocalsMuted) { Image(systemName: player.vocalsMuted ? "mic.slash.fill" : "mic.fill") }
                .toggleStyle(.button)
                .help(player.vocalsMuted ? "Unmute vocals (⌥⌘V)" : "Mute vocals to sing along (⌥⌘V)")
            if player.hasBacking {
                Toggle(isOn: $player.backingMuted) { Image(systemName: player.backingMuted ? "speaker.slash.fill" : "pianokeys") }
                    .toggleStyle(.button)
                    .help(player.backingMuted ? "Unmute backing track (⌥⌘B)" : "Mute backing track (⌥⌘B)")
            }
            if model.hasSecondLines {
                Picker("Show", selection: Bindable(model).lineDisplay) {
                    ForEach(LineDisplay.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
                .help("Show the original lines, the second lines (transliteration or translation), or both (⌥⌘L)")
            }
            Toggle("Follow", isOn: Bindable(model).followPlayback).toggleStyle(.checkbox)
                .help("Scroll the list to the line being sung")
        }
        .disabled(!player.isLoaded)
        .padding(.horizontal).padding(.vertical, 8)
    }
}

/// Waveform with a block per line, so misplaced lines stand out. Click or drag to seek.
struct TimelineView: View {
    @AppStorage(Brand.accentKey) var accentHex = ""
    let model: AppModel
    let player: Player

    var body: some View {
        GeometryReader { geo in
            let dur = max(player.duration, model.project?.duration ?? 0, 0.1)
            let w = geo.size.width, h = geo.size.height
            Canvas { ctx, size in
                let wave = model.waveform
                if !wave.isEmpty {
                    let step = size.width / CGFloat(wave.count)
                    var path = Path()
                    for (i, v) in wave.enumerated() {
                        let x = CGFloat(i) * step, amp = CGFloat(v) * (size.height * 0.45)
                        path.addRect(CGRect(x: x, y: size.height * 0.35 - amp / 2, width: max(step, 1), height: max(amp, 0.5)))
                    }
                    ctx.fill(path, with: .color(.secondary.opacity(0.35)))
                }
                for line in model.project?.lines ?? [] where line.kind != .section {
                    let x0 = CGFloat(line.start / dur) * size.width
                    let x1 = CGFloat(line.end / dur) * size.width
                    let color: Color = line.kind == .extra ? Brand.teal : (line.isUnheard ? .orange : Brand.accent(accentHex))
                    let rect = CGRect(x: x0, y: size.height * 0.75, width: max(x1 - x0, 2), height: size.height * 0.2)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 2),
                             with: .color(color.opacity(line.id == model.selection ? 1 : 0.6)))
                }
                if let loop = player.loop {
                    let x0 = CGFloat(loop.lowerBound / dur) * size.width
                    let x1 = CGFloat(loop.upperBound / dur) * size.width
                    ctx.fill(Path(CGRect(x: x0, y: 0, width: max(x1 - x0, 1), height: size.height)), with: .color(.yellow.opacity(0.15)))
                    for x in [x0, x1] {
                        ctx.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: size.height)), with: .color(.yellow.opacity(0.8)))
                    }
                    ctx.draw(Text("A").font(.caption2.bold()).foregroundColor(.yellow), at: CGPoint(x: x0 + 6, y: 7))
                    ctx.draw(Text("B").font(.caption2.bold()).foregroundColor(.yellow), at: CGPoint(x: x1 - 6, y: 7))
                }
                let px = CGFloat(player.currentTime / dur) * size.width
                ctx.fill(Path(CGRect(x: px - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(Brand.pink))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let t = Double(min(max(g.location.x / w, 0), 1)) * dur
                if NSEvent.modifierFlags.contains(.shift) {
                    // Shift-drag marks a loop from where the drag started.
                    let t0 = Double(min(max(g.startLocation.x / w, 0), 1)) * dur
                    player.setLoop(start: t0, end: t)
                } else {
                    player.seek(to: t)
                }
            })
            .help("Click or drag to move the playhead. Shift-drag to mark a stretch to loop.")
            .frame(width: w, height: h)
        }
    }
}

struct LinesList: View {
    @Bindable var model: AppModel
    let player: Player

    var body: some View {
        let current = model.lineIndex(at: player.currentTime)
        let lines = model.project?.lines ?? []
        ScrollViewReader { proxy in
            List(selection: $model.selection) {
                ForEach(Array(lines.enumerated()), id: \.element.id) { i, line in
                    LineRow(model: model, line: line, isCurrent: i == current)
                        .tag(line.id)
                        .id(line.id)
                        .listRowSeparator(line.stanzaBreakBefore ? .visible : .hidden, edges: .top)
                        .contextMenu { LineMenu(model: model, id: line.id) }
                }
            }
            .onChange(of: current) { _, new in
                guard model.followPlayback, player.isPlaying, let new, new < lines.count else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(lines[new].id, anchor: .center) }
            }
        }
    }
}

struct LineMenu: View {
    let model: AppModel
    let id: SongLine.ID
    var body: some View {
        Button("Play From Here") { model.play(line: id) }
        Button("Loop This Line") { model.loopLine(id) }
        Button("Extend Loop to This Line") { model.extendLoop(to: id) }
            .disabled(model.player.loop == nil)
        Divider()
        Button("Start at Playhead") { model.setStart(id, to: model.player.currentTime) }
        Button("End at Playhead") { model.setEnd(id, to: model.player.currentTime) }
        Button("Move Earlier 0.1 s") { model.nudge(id, by: -0.1) }
        Button("Move Later 0.1 s") { model.nudge(id, by: 0.1) }
        Divider()
        Button("Split at Playhead") { model.splitAtPlayhead(id) }
        Button("Merge With Next Line") { model.mergeWithNext(id) }
        Button("Insert Line Below") { model.insertLine(after: id) }
        if model.hasSecondLines {
            Divider()
            Button("Move Second Lines Down From Here") { model.shiftSecondLines(from: id, by: 1) }
            Button("Move Second Lines Up From Here") { model.shiftSecondLines(from: id, by: -1) }
        }
        Divider()
        Button("Delete Line", role: .destructive) { model.delete(id) }
    }
}

struct LineRow: View {
    let model: AppModel
    let line: SongLine
    let isCurrent: Bool

    var body: some View {
        if line.kind == .section {
            HStack {
                Text(line.text.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Spacer()
                Text(TimeFormat.clock(line.start)).font(.caption).monospacedDigit().foregroundStyle(.tertiary)
            }
            .padding(.top, 6)
        } else {
            HStack(spacing: 8) {
                Button { model.play(line: line.id) } label: { Image(systemName: "play.circle") }
                    .buttonStyle(.borderless).help("Play from this line")
                TimeField(value: line.start) { model.setStart(line.id, to: $0) }
                    .help("Start time. Right-click the line for more timing tools.")
                VStack(alignment: .leading, spacing: 1) {
                    TextField("Lyric", text: Binding(get: { line.text }, set: { v in model.editText(line.id, v) }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? Brand.pink : .primary)
                        .scriptDirection(of: line.text)
                    if model.hasSecondLines {
                        TextField("Second line", text: Binding(get: { line.secondary ?? "" },
                                                               set: { v in model.editSecondary(line.id, v) }))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .scriptDirection(of: line.secondary ?? "")
                    }
                }
                TimeField(value: line.end) { model.setEnd(line.id, to: $0) }
                    .foregroundStyle(.secondary)
                Badge(line: line)
                Button { model.setStart(line.id, to: model.player.currentTime) } label: {
                    Image(systemName: "arrow.right.to.line")
                }
                .buttonStyle(.borderless)
                .help("Set this line's start to the playhead")
            }
            .padding(.vertical, 2)
            .background(isCurrent ? Brand.pink.opacity(0.10) : .clear)
        }
    }
}

struct Badge: View {
    let line: SongLine
    var body: some View {
        Group {
            if line.kind == .extra {
                Image(systemName: "plus.bubble").foregroundStyle(Brand.teal)
                    .help("Sung, but not in the lyrics hint. Keep, edit, or delete it.")
            } else if line.isUnheard {
                Image(systemName: "questionmark.circle").foregroundStyle(.orange)
                    .help("Not heard in this track. Its time is a guess.")
            } else if line.heardRatio < 0.5 {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.yellow)
                    .help("Under half of this line's words were heard clearly. Check its timing.")
            } else {
                Image(systemName: "checkmark.circle").foregroundStyle(.green.opacity(0.6))
                    .help("\(Int(line.heardRatio * 100))% of words heard")
            }
        }
        .frame(width: 18)
    }
}

/// An `m:ss.cc` field that applies when you press Return or leave it.
struct TimeField: View {
    let value: Double
    let commit: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0:00.00", text: $text)
            .textFieldStyle(.plain)
            .monospacedDigit()
            .frame(width: 64)
            .focused($focused)
            .onAppear { text = TimeFormat.clock(value) }
            .onChange(of: value) { _, v in if !focused { text = TimeFormat.clock(v) } }
            .onSubmit(apply)
            .onChange(of: focused) { _, f in if !f { apply() } }
    }

    private func apply() {
        if let v = TimeFormat.parse(text), abs(v - value) > 0.004 { commit(v) }
        text = TimeFormat.clock(TimeFormat.parse(text) ?? value)
    }
}

// MARK: - Toolbar

struct Toolbar: ToolbarContent {
    @Bindable var model: AppModel

    var body: some ToolbarContent {
        ToolbarItemGroup {
            SettingsLink { Label("Settings", systemImage: "gearshape") }
                .help("Settings: accent color, where models are kept (⌘,)")
            Menu {
                Section("Elgato Prompter") {
                    ForEach([ExportFormat.prompterText, .prompterRTF, .prompterWord, .markdown]) { f in
                        Button(f.title) { model.export(f) }
                    }
                }
                Section("Timed") {
                    ForEach([ExportFormat.srt, .vtt, .lrc, .ass]) { f in Button(f.title) { model.export(f) } }
                }
                Section("Video") {
                    Button("Lyric Video Timeline for DaVinci Resolve / Final Cut (.fcpxml)") { model.export(.fcpxml) }
                }
                Section("Apple Music and Distributors") {
                    Button(ExportFormat.ttml.title) { model.export(.ttml) }
                    Button("Check Lyrics for Distributors…") { model.checkLyrics() }
                }
                Section("Options") {
                    Toggle("Include [section] headings", isOn: $model.exportOptions.includeSections)
                    Toggle("Show start times in scripts", isOn: $model.exportOptions.includeTimestamps)
                    Toggle("Leave out lines not heard", isOn: $model.exportOptions.skipUnheardLines)
                    Toggle("Word times in LRC", isOn: $model.exportOptions.lrcWordTimes)
                    Toggle("3-2-1 dots before lines after a long gap (ASS)", isOn: $model.exportOptions.countdown)
                    Picker("Second Lines", selection: $model.exportOptions.secondLines) {
                        ForEach(SecondLineExport.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Lyric Video Shape", selection: $model.exportOptions.videoShape) {
                        ForEach(VideoShape.allCases) { Text($0.title).tag($0) }
                    }
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .disabled(model.project == nil)
            .help("Export for the Elgato Prompter, or as subtitles")
        }
    }
}

// MARK: - Second lines

/// A transliteration or translation to show under each line.
struct SecondLinesBox: View {
    @Bindable var model: AppModel

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                TextEditor(text: $model.secondText)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 70)
                    .overlay(alignment: .topLeading) {
                        if model.secondText.isEmpty {
                            Text("Optional: paste a transliteration or translation, with the same blank lines between verses. It shows under each line.")
                                .foregroundStyle(.tertiary).padding(6).allowsHitTesting(false)
                        }
                    }
                HStack {
                    Button("Load…") { model.chooseSecondLines() }
                        .help("Plain text pairs by rows; LRC, SRT, VTT or TTML pairs by time")
                    Menu("Pair") {
                        Button("By Rows") { model.pairSecondLinesByRows() }
                        Button("By Audio") { model.pairSecondLinesByAudio() }
                            .disabled(model.project?.recognized.isEmpty != false)
                    }
                    .fixedSize()
                    .disabled(model.project == nil || model.secondText.isEmpty)
                    .help("By Rows follows verses and rows. By Audio lines the second text up with what was heard, for rows that don't match.")
                    Button("Clear") { model.clearSecondLines() }.disabled(!model.hasSecondLines)
                }
            }
            .padding(4)
        } label: {
            Text("Second lines")
        }
    }
}

extension View {
    /// Right-align Arabic, Hebrew and other right-to-left text. (The text system already lays each
    /// line out in its own direction, so punctuation lands on the correct side.)
    func scriptDirection(of text: String) -> some View {
        let rtl = TextDirection.isRightToLeft(text)
        return multilineTextAlignment(rtl ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: rtl ? .trailing : .leading)
    }
}

/// Playback speed from 0.5× to 2× in 0.05 steps, with presets. Pitch is unchanged.
struct SpeedControl: View {
    @Bindable var player: Player

    var body: some View {
        HStack(spacing: 2) {
            Button { player.changeRate(by: -1) } label: { Image(systemName: "tortoise") }
                .buttonStyle(.borderless)
                .disabled(player.rate <= Player.rateRange.lowerBound)
                .help("Slower by 0.05× (⌥⌘-)")
            Menu(Player.rateLabel(player.rate)) {
                ForEach(Player.ratePresets, id: \.self) { r in
                    Button(Player.rateLabel(r) + (r == 1 ? " (normal)" : "")) { player.rate = r }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .frame(minWidth: 52)
            .monospacedDigit()
            .help("Playback speed. The pitch stays the same. ⌥⌘0 resets to 1×.")
            Button { player.changeRate(by: 1) } label: { Image(systemName: "hare") }
                .buttonStyle(.borderless)
                .disabled(player.rate >= Player.rateRange.upperBound)
                .help("Faster by 0.05× (⌥⌘=)")
        }
    }
}

/// Key change for playback, with the detected key and vocal range before and after the change.
struct KeyControl: View {
    let model: AppModel
    @Bindable var player: Player
    @State private var showing = false

    var label: String {
        let shift = player.semitones == 0 ? "" : " " + KeyControl.signed(player.semitones)
        if let key = model.keyAnalysis?.songKey { return key.shifted(by: player.semitones).description + shift }
        return "Key" + shift
    }

    static func signed(_ n: Int) -> String { n > 0 ? "+\(n)" : "\(n)" }

    var body: some View {
        Button { showing.toggle() } label: {
            Label(label, systemImage: "tuningfork").labelStyle(.titleAndIcon)
        }
        .buttonStyle(.borderless)
        .help("Change the key of playback, and see the song's key and the vocal range (⌥⌘[ lower, ⌥⌘] higher)")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            KeyPanel(model: model, player: player).padding().frame(width: 360)
        }
    }
}

struct KeyPanel: View {
    let model: AppModel
    @Bindable var player: Player

    var body: some View {
        let n = player.semitones
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Key change").font(.headline)
                Spacer()
                Stepper(value: $player.semitones, in: Player.semitoneRange) {
                    Text(n == 0 ? "Original" : "\(KeyControl.signed(n)) semitone\(abs(n) == 1 ? "" : "s")")
                        .monospacedDigit()
                }
                Button("Reset") { player.semitones = 0 }.disabled(n == 0)
            }
            Text("Moves the vocals and backing up or down together, at the same speed. Playback only: exports keep the original audio. Each semitone is one piano key; 12 is an octave. Changes bigger than 2 or 3 make voices sound less natural.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            if model.isAnalyzingKey {
                HStack { ProgressView().controlSize(.small); Text("Listening for the key and range…") }
            } else if let a = model.keyAnalysis, a.songKey == nil, a.vocalKey == nil, a.range == nil {
                Text("No key detected. The audio may be silent, too short, or have no clear notes.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if let a = model.keyAnalysis {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    if let key = a.songKey {
                        GridRow {
                            Text("Song key").foregroundStyle(.secondary)
                            Text(n == 0 ? key.description : "\(key.shifted(by: n)) (was \(key))").bold()
                        }
                        if let alt = a.alternative {
                            GridRow { Text(""); Text("Could also be heard as \(alt.shifted(by: n))").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    if let v = a.vocalKey, v != a.songKey {
                        GridRow {
                            Text("Melody fits").foregroundStyle(.secondary)
                            Text(v.shifted(by: n).description)
                        }
                    }
                    if let r = a.range {
                        GridRow {
                            Text("Vocal range").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(n == 0 ? r.description : "\(r.shifted(by: n).description) (was \(r.description))").bold()
                                Text("Lowest to highest note sung · \(r.spanDescription)").font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                let fits = r.shifted(by: n).fittingVoiceTypes
                                Text(fits.isEmpty ? "Wider than one typical voice type." : "Fits a typical \(fits.joined(separator: " or ")) range.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let key = a.songKey?.shifted(by: n) {
                    Text("For a live pitch-correction plugin: key **\(key.tonicName)**, scale **\(key.isMinor ? "minor" : "major")**.")
                        .font(.callout)
                }
                Text("Found on this Mac from the audio, so treat it as a good guess. The range is most accurate from an isolated vocal track; from a full mix it can pick up bass notes.")
                    .font(.caption).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            } else if model.audioURL != nil {
                Text("Couldn't find the key in this audio.").foregroundStyle(.secondary)
            } else {
                Text("Choose a vocals track to find its key and range.").foregroundStyle(.secondary)
            }
        }
    }
}

/// Loop on or off, showing the looped stretch.
struct LoopButton: View {
    let model: AppModel
    let player: Player

    var body: some View {
        Button { model.toggleLoop() } label: {
            if let loop = player.loop {
                Label("\(TimeFormat.clock(loop.lowerBound))–\(TimeFormat.clock(loop.upperBound))", systemImage: "repeat")
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
            } else {
                Image(systemName: "repeat")
            }
        }
        .buttonStyle(.borderless)
        .help(player.loop == nil
              ? "Loop the selected line (⌘L). Or right-click lines to loop several, shift-drag on the timeline, or set A and B at the playhead (⌃⌘A, ⌃⌘B)."
              : "Stop looping (⌘L)")
    }
}

/// The carryMEok text logo, small, above the audio controls.
struct LogoView: View {
    @Environment(\.colorScheme) private var scheme

    /// From the app bundle, or from the repo's docs folder when run with `swift run`.
    static let image: NSImage? = {
        if let url = Bundle.main.url(forResource: "logo-text", withExtension: "png"), let img = NSImage(contentsOf: url) { return img }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return NSImage(contentsOf: repo.appendingPathComponent("docs/logo-text.png"))
    }()

    var body: some View {
        if let img = Self.image {
            let logo = Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(height: 32)
            Group {
                if scheme == .dark {
                    // The logo's dark outline would vanish on a dark background; a soft light glow keeps its shape.
                    logo.shadow(color: .white.opacity(0.55), radius: 0.8).shadow(color: .white.opacity(0.35), radius: 2)
                } else {
                    logo
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("carryMEok")
        }
    }
}

/// The Transcribe button: teal (#23ABA7) in light and dark mode, whether or not the window is in
/// front. Black text reads at 7.5:1 on it; white would only manage 2.8:1.
/// Disabled (before a song is chosen), the teal is a faint tint and the text is the window's own
/// text color at 60%, still over 5:1 in light and dark mode. Fading the whole button instead left
/// the label at 1.5:1 in dark mode.
struct TealButtonStyle: ButtonStyle {
    static let teal = Brand.teal
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? Color.black : Color.primary.opacity(0.6))
            .padding(.vertical, 7)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Self.teal.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.25)))
            .contentShape(Rectangle())
    }
}

/// Colors from the logo and banner. Each has a light-mode shade dark enough to read on white and a
/// dark-mode shade light enough to read on black (all at least 4.5:1 as text).
enum Brand {
    /// Pink (#FF5EA1) for the line being sung. Light mode uses the same hue, deepened to
    /// #E60060 so it reads on white (4.6:1; #FF5EA1 itself is only 2.9:1 there).
    static let pink = adaptive(light: 0xE60060, dark: 0xFF5EA1)
    /// The settings key for a custom accent color ("#RRGGBB"); empty for the brand purple.
    static let accentKey = "accentColor"

    /// The logo's "ok" purple (#C7A1F4) family, the default accent. Light #7A45C8, dark #9A6BE0, so
    /// white text on a selection still reads.
    static let brandPurple = adaptive(light: 0x7A45C8, dark: 0x9A6BE0)
    static let brandPurpleHex: UInt32 = 0x9A6BE0

    /// The app accent: the brand purple, or the color picked in Settings.
    static var purple: Color { accent(UserDefaults.standard.string(forKey: accentKey) ?? "") }

    /// A picked color, adjusted per appearance so it reads on the window background: deepened a
    /// little in light mode, lightened a little in dark mode, only as far as needed.
    static func accent(_ hex: String) -> Color {
        guard let c = ColorContrast.parse(hex) else { return brandPurple }
        return adaptive(light: ColorContrast.readable(c, on: 0xFFFFFF), dark: ColorContrast.readable(c, on: 0x1E1E1E))
    }
    /// The Transcribe button's teal, also used for extra sung lines.
    static let teal = Color(red: 0x23 / 255, green: 0xAB / 255, blue: 0xA7 / 255)

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        func ns(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                    blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? ns(dark) : ns(light)
        })
    }
}
