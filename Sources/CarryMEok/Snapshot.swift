import AppKit
import SwiftUI

/// Renders the main window offscreen to a PNG once transcription finishes. Used for testing
/// and README screenshots; not part of normal use.
@MainActor
enum Snapshot {
    static func run(output: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let args = CommandLine.arguments
        let model = AppModel()
        model.applyLaunchArguments(args.filter { $0 != output.path })
        let at = args.firstIndex(of: "--at").flatMap { Double(args[$0 + 1]) } ?? 30

        let size = NSSize(width: 1200, height: 800)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: ContentView(model: model).frame(width: size.width, height: size.height))

        Task {
            while model.isWorking || (model.project == nil && model.audioURL != nil && !isFailed(model)) {
                try? await Task.sleep(for: .milliseconds(200))
            }
            model.player.seek(to: at)
            if let i = args.firstIndex(of: "--play-seconds"), let secs = Double(args[i + 1]) {
                // Play muted vocals over the backing for a while, seeking once midway, then report sync.
                model.player.vocalsMuted = true
                model.player.play()
                try? await Task.sleep(for: .seconds(secs / 2))
                print("while playing:", model.player.trackPositions)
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

    private static func isFailed(_ m: AppModel) -> Bool { if case .failed = m.status { true } else { false } }
}
