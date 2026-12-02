import AppKit
import CarryCore
import SwiftUI

struct CarryMEokApp: App {
    @State private var model = AppModel()

    init() {
        // When launched with `swift run` there's no app bundle; make it a normal foreground app.
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApplication.shared.activate() }
    }

    var body: some Scene {
        Window("carryMEok", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 600)
                .task { model.applyLaunchArguments(CommandLine.arguments) }
        }
        .commands {
            HelpCommands()
            CommandGroup(replacing: .newItem) {
                Button("Choose Audio…") { model.chooseAudio() }.keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Load Lyrics…") { model.chooseLyrics() }.keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Open Project…") { model.openProjectPanel() }.keyboardShortcut("o")
                Button("Import Timed Lyrics…") { model.importTimedLyricsPanel() }.keyboardShortcut("i", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .undoRedo) {
                Button(model.history.undoName.map { "Undo \($0)" } ?? "Undo") { model.undo() }
                    .keyboardShortcut("z")
                Button(model.history.redoName.map { "Redo \($0)" } ?? "Redo") { model.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Project") { model.saveProject() }.keyboardShortcut("s").disabled(model.project == nil)
                Button("Save Project As…") { model.saveProject(as: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(model.project == nil)
            }
            CommandMenu("Playback") {
                Button(model.player.isPlaying ? "Pause" : "Play") { model.player.toggle() }
                    .keyboardShortcut(.return, modifiers: .command)
                Button("Back 5 Seconds") { model.player.skip(-5) }.keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Forward 5 Seconds") { model.player.skip(5) }.keyboardShortcut(.rightArrow, modifiers: .command)
                Divider()
                Button("Slower") { model.player.changeRate(by: -1) }.keyboardShortcut("-", modifiers: [.command, .option])
                Button("Faster") { model.player.changeRate(by: 1) }.keyboardShortcut("=", modifiers: [.command, .option])
                Button("Normal Speed") { model.player.rate = 1 }.keyboardShortcut("0", modifiers: [.command, .option])
                Divider()
                Button(model.player.loop == nil ? "Loop Selected Line" : "Stop Looping") { model.toggleLoop() }
                    .keyboardShortcut("l")
                Button("Set Loop Start (A) at Playhead") { model.player.setLoop(start: model.player.currentTime) }
                    .keyboardShortcut("a", modifiers: [.command, .control])
                Button("Set Loop End (B) at Playhead") { model.player.setLoop(end: model.player.currentTime) }
                    .keyboardShortcut("b", modifiers: [.command, .control])
                Divider()
                Button("Key Down a Semitone") { model.player.semitones -= 1 }.keyboardShortcut("[", modifiers: [.command, .option])
                Button("Key Up a Semitone") { model.player.semitones += 1 }.keyboardShortcut("]", modifiers: [.command, .option])
                Button("Original Key") { model.player.semitones = 0 }
                Divider()
                Toggle("Mute Vocals", isOn: Bindable(model.player).vocalsMuted)
                    .keyboardShortcut("v", modifiers: [.command, .option])
                Toggle("Mute Backing Track", isOn: Bindable(model.player).backingMuted)
                    .keyboardShortcut("b", modifiers: [.command, .option])
                    .disabled(!model.player.hasBacking)
                Button("Choose Backing Track…") { model.chooseBacking() }
                Button("Show: \(model.lineDisplay.next.title)") { model.lineDisplay = model.lineDisplay.next }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                    .disabled(!model.hasSecondLines)
                Divider()
                Button("Start Selected Line at Playhead, Select Next") { model.stampSelected() }
                    .keyboardShortcut("t", modifiers: .command)
                    .disabled(model.project == nil)
            }
        }
        Settings { SettingsView() }
        Window("carryMEok Help", id: "help") { HelpView() }
            .defaultSize(width: 1000, height: 760)
    }
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    // Developer aid: render the window to a PNG without showing it, e.g. on a locked or headless Mac.
    // CarryMEok <audio> [lyrics] --transcribe --snapshot out.png [--at seconds]
    MainActor.assumeIsolated { Snapshot.run(output: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
} else {
    CarryMEokApp.main()
}
