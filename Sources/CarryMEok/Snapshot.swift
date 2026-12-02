import AppKit
import CarryCore
import SwiftUI
import WebKit

/// Renders the main window offscreen to a PNG once transcription finishes. Used for testing
/// and README screenshots; not part of normal use.
@MainActor
enum Snapshot {
    static func run(output: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--help-page") {
            helpPage(args[i + 1], output: output)
            app.run()
            return
        }
        let model = AppModel()
        let secondPath = args.firstIndex(of: "--second").map { args[$0 + 1] }
        model.applyLaunchArguments(args.filter { $0 != output.path && $0 != secondPath })
        let at = args.firstIndex(of: "--at").flatMap { Double(args[$0 + 1]) } ?? 30

        let size = NSSize(width: 1200, height: 800)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        if args.contains("--dark") { window.appearance = NSAppearance(named: .darkAqua) }
        if args.contains("--check-sheet") {
            // Render the distributor check instead of the window, once the lines exist.
            window.contentView = NSHostingView(rootView: CheckSnapshot(model: model)
                .background(Color(nsColor: .windowBackgroundColor)))
            window.setContentSize(NSSize(width: 560, height: 520))
        } else if args.contains("--settings") {
            window.contentView = NSHostingView(rootView: SettingsView().background(Color(nsColor: .windowBackgroundColor)))
            window.setContentSize(NSSize(width: 560, height: 820))
        } else if args.contains("--key-panel") {
            // Render the key popover's contents instead of the window.
            window.contentView = NSHostingView(rootView: KeyPanel(model: model, player: model.player).padding().frame(width: 360)
                .background(Color(nsColor: .windowBackgroundColor)))
            window.setContentSize(NSSize(width: 360, height: 420))
        } else {
            // An opaque window background: offscreen, unpainted areas would otherwise come out black.
            window.contentView = NSHostingView(rootView: ContentView(model: model).frame(width: size.width, height: size.height)
                .background(Color(nsColor: .windowBackgroundColor)))
        }

        Task {
            while model.isWorking || model.isAnalyzingKey || (model.project == nil && model.audioURL != nil && !isFailed(model)) {
                try? await Task.sleep(for: .milliseconds(200))
            }
            if let i = args.firstIndex(of: "--second"), let text = try? String(contentsOfFile: args[i + 1], encoding: .utf8) {
                model.secondText = text
                model.pairSecondLinesByRows()
            }
            model.player.seek(to: at)
            if let i = args.firstIndex(of: "--loop"), let a = Double(args[i + 1]), let b = Double(args[i + 2]) {
                model.player.loop = a...b
            }
            if let i = args.firstIndex(of: "--rate"), let r = Float(args[i + 1]) { model.player.rate = r }
            if let i = args.firstIndex(of: "--semitones"), let n = Int(args[i + 1]) { model.player.semitones = n }
            if let i = args.firstIndex(of: "--play-seconds"), let secs = Double(args[i + 1]) {
                // Play muted vocals over the backing for a while, seeking once midway, then report sync.
                model.player.vocalsMuted = true
                model.player.play()
                try? await Task.sleep(for: .seconds(secs / 2))
                print("while playing:", model.player.trackPositions, "playhead:", model.player.currentTime)
                model.player.seek(to: at + 20)
                try? await Task.sleep(for: .seconds(secs / 2))
                print("while playing after seek:", model.player.trackPositions)
                model.player.pause()
                print("positions after play+seek:", model.player.trackPositions, "playhead:", model.player.currentTime)
            }
            if let i = model.lineIndex(at: at) { model.selection = model.project?.lines[i].id }
            try? await Task.sleep(for: .milliseconds(800))
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: output)
            print("wrote \(output.path)")
            exit(0)
        }
        app.run()
    }

    /// Render one Help tutorial (e.g. `human-washing-ai.md`) with WebKit's own snapshot.
    static func helpPage(_ file: String, output: URL) {
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 1800))
        if CommandLine.arguments.contains("--dark") { web.appearance = NSAppearance(named: .darkAqua) }
        let window = NSWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = web
        let folder = HelpModel.folder
        let markdown = (try? String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)) ?? "# Missing"
        web.loadHTMLString(HelpPage.page(MarkdownHTML.render(markdown)), baseURL: folder.appendingPathComponent(file))
        Task {
            try? await Task.sleep(for: .seconds(2))
            let image = try? await web.takeSnapshot(configuration: nil)
            if let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: output)
                print("wrote \(output.path)")
            }
            exit(0)
        }
    }

    private static func isFailed(_ m: AppModel) -> Bool { if case .failed = m.status { true } else { false } }
}

private struct CheckSnapshot: View {
    let model: AppModel
    var body: some View {
        if let p = model.project {
            LyricsCheckView(model: model, sheet: .init(issues: LyricsCheck.run(p, options: model.exportOptions), forExport: true))
        } else { Text("…") }
    }
}
