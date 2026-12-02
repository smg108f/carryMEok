import AppKit
import CarryCore
import SwiftUI

/// carryMEok > Settings… (⌘,), also the gear in the toolbar.
struct SettingsView: View {
    var body: some View {
        Form {
            AccentSection()
            ModelsSection()
            Section("Apple speech models") {
                Text("""
                    The Apple engine's language models are managed by macOS, not carryMEok. macOS downloads each \
                    language the first time it's used, keeps it in a protected system folder shared with Dictation \
                    and Siri, and removes unused ones on its own when space runs low.
                    """)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .frame(minHeight: 520)
    }
}

// MARK: - Accent color

struct AccentSection: View {
    @AppStorage(Brand.accentKey) var accentHex = ""

    var body: some View {
        Section {
            ColorPicker("Accent color", selection: Binding(
                get: { ColorContrast.parse(accentHex).map(Self.color) ?? Self.color(Brand.brandPurpleHex) },
                set: { accentHex = Self.hex($0).map(ColorContrast.hexString) ?? "" }
            ), supportsOpacity: false)
            HStack(spacing: 14) {
                Swatch(appearance: .aqua, color: Brand.accent(accentHex))
                Swatch(appearance: .darkAqua, color: Brand.accent(accentHex))
                Spacer()
                Button("Reset to carryMEok Purple") { accentHex = "" }
                    .disabled(accentHex.isEmpty)
            }
        } header: {
            Text("Appearance")
        } footer: {
            Text("Used for buttons, the lyric blocks on the waveform and other highlights. It is deepened a little in light mode and lightened a little in dark mode when needed, so text in it stays readable.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static func hex(_ color: Color) -> UInt32? {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func b(_ v: CGFloat) -> UInt32 { UInt32(min(max((v * 255).rounded(), 0), 255)) }
        return b(c.redComponent) << 16 | b(c.greenComponent) << 8 | b(c.blueComponent)
    }
}

/// A sample of the accent in light or dark mode.
struct Swatch: View {
    let appearance: NSAppearance.Name
    let color: Color
    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4).fill(color).frame(width: 18, height: 18)
            Text("Sample").foregroundStyle(color).bold()
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .windowBackgroundColor)))
        .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light)
        .help(appearance == .darkAqua ? "In dark mode" : "In light mode")
    }
}

// MARK: - Whisper models

struct ModelsSection: View {
    @AppStorage(WhisperEngine.storageKey) var customPath = ""
    @State private var models: [StoredModel] = []
    @State private var moving = false
    @State private var errorText: String?
    @State private var confirmDelete: StoredModel?

    var body: some View {
        Section {
            LabeledContent("Download location") {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(WhisperEngine.storage.path(percentEncoded: false))
                        .font(.caption).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                        .multilineTextAlignment(.trailing)
                    if !WhisperEngine.isStorageAvailable {
                        Label("Not available. Is the drive plugged in?", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            HStack {
                if moving { ProgressView().controlSize(.small); Text("Moving models…").foregroundStyle(.secondary) }
                Spacer()
                Button("Show in Finder") { reveal(WhisperEngine.storage) }
                    .disabled(!WhisperEngine.isStorageAvailable)
                Button("Use Default") { change(to: nil) }.disabled(customPath.isEmpty || moving)
                Button("Choose…") { choose() }.disabled(moving)
            }
            if let errorText {
                Text(errorText).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Speech models (Whisper and Omnilingual)")
        } footer: {
            Text("""
                An external drive is fine, but use fast storage: a model is read in full each time you transcribe, \
                so a fast SSD (USB-C or Thunderbolt) loads it in seconds, while a hard drive, USB stick or network \
                folder can add a minute or more. If the drive is unplugged, the Apple engine still works; Whisper and Omnilingual \
                wait until the drive is back or you choose another folder.
                """)
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }

        Section("Downloaded models") {
            if models.isEmpty {
                Text(WhisperEngine.isStorageAvailable ? "None yet. A model downloads the first time you transcribe with it."
                                                      : "Can't see the models folder right now.")
                    .foregroundStyle(.secondary)
            }
            ForEach(models) { m in
                HStack {
                    Text(m.title)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: m.bytes, countStyle: .file))
                        .monospacedDigit().foregroundStyle(.secondary)
                    Button { reveal(m.folder) } label: { Image(systemName: "folder") }
                        .buttonStyle(.borderless).help("Show in Finder")
                    Button(role: .destructive) { confirmDelete = m } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help("Delete this model")
                }
            }
        }
        .task(id: customPath) { await refresh() }
        .confirmationDialog("Delete the \(confirmDelete?.title ?? "") model?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }
        ), presenting: confirmDelete) { model in
            Button("Delete", role: .destructive) {
                do { try FileManager.default.removeItem(at: model.folder) } catch { errorText = error.localizedDescription }
                Task { await refresh() }
            }
        } message: { _ in
            Text("It downloads again the next time you transcribe with it.")
        }
    }

    struct StoredModel: Identifiable, Sendable {
        let id: String
        let title: String
        let folder: URL
        let bytes: Int64
    }

    func refresh() async {
        let found = await Task.detached(priority: .utility) { () -> [StoredModel] in
            var all = WhisperEngine.downloadedModels().map {
                StoredModel(id: $0.model.id, title: "Whisper \($0.model.title)", folder: $0.folder, bytes: WhisperEngine.size(of: $0.folder))
            }
            if WhisperEngine.isStorageAvailable, OmnilingualEngine.isDownloaded {
                let f = OmnilingualEngine.folder
                all.append(StoredModel(id: "omnilingual", title: "Omnilingual ASR \(OmnilingualEngine.modelTitle)", folder: f, bytes: WhisperEngine.size(of: f)))
            }
            return all
        }.value
        models = found
    }

    func reveal(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        panel.message = "Choose where carryMEok keeps Whisper and Omnilingual models. A fast SSD is best."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        change(to: url)
    }

    /// Switch folders, offering to bring the models already downloaded along.
    func change(to new: URL?) {
        errorText = nil
        let old = WhisperEngine.storage
        let target = new ?? WhisperEngine.defaultStorage
        guard target.standardizedFileURL != old.standardizedFileURL else { return }
        var existing = WhisperEngine.downloadedModels().map(\.folder)
        if WhisperEngine.isStorageAvailable, OmnilingualEngine.isDownloaded { existing.append(OmnilingualEngine.folder) }
        var move = false
        if !existing.isEmpty {
            let bytes = existing.reduce(Int64(0)) { $0 + WhisperEngine.size(of: $1) }
            let alert = NSAlert()
            alert.messageText = "Move your downloaded models to the new folder?"
            alert.informativeText = "\(existing.count) model\(existing.count == 1 ? "" : "s"), \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)). If you don't move them, they stay where they are and download again into the new folder when needed."
            alert.addButton(withTitle: "Move")
            alert.addButton(withTitle: "Don't Move")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn: move = true
            case .alertSecondButtonReturn: move = false
            default: return
            }
        }
        if move {
            moving = true
            Task {
                let result = await Task.detached(priority: .userInitiated) { () -> String? in
                    do { try WhisperEngine.moveModels(from: old, to: target); return nil } catch { return error.localizedDescription }
                }.value
                moving = false
                if let result {
                    errorText = "Couldn't move everything: \(result) The folder was not changed."
                } else {
                    customPath = new?.path(percentEncoded: false) ?? ""
                }
                await refresh()
            }
        } else {
            customPath = new?.path(percentEncoded: false) ?? ""
        }
    }
}
