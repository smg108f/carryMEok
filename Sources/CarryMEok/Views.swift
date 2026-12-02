import CarryCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            SetupPane(model: model, player: model.player)
                .navigationSplitViewColumnWidth(min: 280, ideal: 330, max: 480)
        } detail: {
            EditorPane(model: model)
        }
        .navigationTitle(model.title + (model.isDirty ? " — Edited" : ""))
        .toolbar { Toolbar(model: model) }
        .dropDestination(for: URL.self) { urls, _ in
            model.open(urls); return true
        }
    }
}

// MARK: - Left: audio, lyrics hint, transcribe

struct SetupPane: View {
    @Bindable var model: AppModel
    @Bindable var player: Player

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                        .frame(minHeight: 160)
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
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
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
            .help("Both run on this Mac. Apple is fast and built in. WhisperKit runs OpenAI's Whisper model locally and downloads it once, on first use.")
            if model.engine == .whisper {
                let _ = model.whisperDownloadsChanged // refresh the ✓ marks after a download
                Picker("Model", selection: $model.whisperModel) {
                    ForEach(WhisperModel.all) { m in
                        Text(m.label + (WhisperEngine.isDownloaded(m) ? "  ✓ downloaded" : "")).tag(m.variant)
                    }
                }
                .help("Bigger models are slower and usually more accurate. A model downloads the first time you use it.")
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
            if model.engine == .whisper {
                Section("Whisper languages") {
                    ForEach(languages) { Text($0.label).tag($0.code) }
                }
            }
        }
        .labelsHidden()
        .help(model.engine == .apple
              ? "Automatic uses the lyrics' media-language, or your Mac's language. Languages not on this Mac yet are downloaded by macOS the first time you use them."
              : "Automatic uses the lyrics' media-language, or lets Whisper detect the language. One Whisper model covers all of these languages.")
        .task { await model.loadLanguages() }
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
                .frame(height: 150)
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

        VStack(spacing: 8) {
            Text(prev?.text ?? " ").font(.title3).foregroundStyle(.tertiary).lineLimit(1)
            if let idx {
                wordsText(lines[idx], t: t).font(.system(size: 30, weight: .semibold)).lineLimit(2)
                    .multilineTextAlignment(.center)
            } else {
                Text(lines.isEmpty ? " " : "♪").font(.system(size: 30)).foregroundStyle(.secondary)
            }
            Text(next?.text ?? " ").font(.title3).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background.secondary)
    }

    func wordsText(_ line: SongLine, t: Double) -> Text {
        guard !line.words.isEmpty else { return Text(line.text) }
        var result = AttributedString()
        for (i, w) in line.words.enumerated() {
            let sungAlready = w.start <= t
            var piece = AttributedString(w.text)
            piece.foregroundColor = sungAlready ? Color.accentColor : Color.primary.opacity(0.55)
            if sungAlready && t < w.end { piece.underlineStyle = .single }
            result += piece
            if i + 1 < line.words.count { result += AttributedString(" ") }
        }
        return Text(result)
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
            Picker("Speed", selection: $player.rate) {
                Text("0.5×").tag(Float(0.5)); Text("0.75×").tag(Float(0.75)); Text("1×").tag(Float(1))
            }
            .labelsHidden().frame(width: 70).help("Playback speed")
            Toggle(isOn: $player.vocalsMuted) { Image(systemName: player.vocalsMuted ? "mic.slash.fill" : "mic.fill") }
                .toggleStyle(.button)
                .help(player.vocalsMuted ? "Unmute vocals (⌥⌘V)" : "Mute vocals to sing along (⌥⌘V)")
            if player.hasBacking {
                Toggle(isOn: $player.backingMuted) { Image(systemName: player.backingMuted ? "speaker.slash.fill" : "pianokeys") }
                    .toggleStyle(.button)
                    .help(player.backingMuted ? "Unmute backing track (⌥⌘B)" : "Mute backing track (⌥⌘B)")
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
                    let color: Color = line.kind == .extra ? .purple : (line.isUnheard ? .orange : .accentColor)
                    let rect = CGRect(x: x0, y: size.height * 0.75, width: max(x1 - x0, 2), height: size.height * 0.2)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 2),
                             with: .color(color.opacity(line.id == model.selection ? 1 : 0.6)))
                }
                let px = CGFloat(player.currentTime / dur) * size.width
                ctx.fill(Path(CGRect(x: px - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.red))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                player.seek(to: Double(min(max(g.location.x / w, 0), 1)) * dur)
            })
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
        Divider()
        Button("Start at Playhead") { model.setStart(id, to: model.player.currentTime) }
        Button("End at Playhead") { model.setEnd(id, to: model.player.currentTime) }
        Button("Move Earlier 0.1 s") { model.nudge(id, by: -0.1) }
        Button("Move Later 0.1 s") { model.nudge(id, by: 0.1) }
        Divider()
        Button("Split at Playhead") { model.splitAtPlayhead(id) }
        Button("Merge With Next Line") { model.mergeWithNext(id) }
        Button("Insert Line Below") { model.insertLine(after: id) }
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
                TextField("Lyric", text: Binding(get: { line.text }, set: { v in model.editText(line.id, v) }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? Color.accentColor : .primary)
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
            .background(isCurrent ? Color.accentColor.opacity(0.08) : .clear)
        }
    }
}

struct Badge: View {
    let line: SongLine
    var body: some View {
        Group {
            if line.kind == .extra {
                Image(systemName: "plus.bubble").foregroundStyle(.purple)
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
            Menu {
                Section("Elgato Prompter") {
                    ForEach([ExportFormat.prompterText, .prompterRTF, .prompterWord, .markdown]) { f in
                        Button(f.title) { model.export(f) }
                    }
                }
                Section("Timed") {
                    ForEach([ExportFormat.srt, .vtt, .lrc]) { f in Button(f.title) { model.export(f) } }
                }
                Section("Options") {
                    Toggle("Include [section] headings", isOn: $model.exportOptions.includeSections)
                    Toggle("Show start times in scripts", isOn: $model.exportOptions.includeTimestamps)
                    Toggle("Leave out lines not heard", isOn: $model.exportOptions.skipUnheardLines)
                    Toggle("Word times in LRC", isOn: $model.exportOptions.lrcWordTimes)
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .disabled(model.project == nil)
            .help("Export for the Elgato Prompter, or as subtitles")
        }
    }
}
