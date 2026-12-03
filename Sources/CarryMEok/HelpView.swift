import AppKit
import CarryCore
import SwiftUI
import WebKit

/// The tutorials, bundled with the app and shown offline in their own window (Help menu).
@MainActor @Observable
final class HelpModel {
    static let shared = HelpModel()

    struct Page: Identifiable, Hashable {
        let file: String
        let title: String
        var id: String { file }
    }

    static let pages = [
        Page(file: "interface-walkthrough.md", title: "Interface Walkthrough"),
        Page(file: "much-ado-about-localization.md", title: "Much Ado About Localization"),
        Page(file: "language-learning-with-suno.md", title: "Language Learning with SUNO"),
        Page(file: "human-washing-ai.md", title: "Human Washing AI"),
    ]

    var current = pages[0].file

    /// The tutorials folder: in the app bundle, or the repo's docs when run with `swift run`.
    static var folder: URL {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Help", isDirectory: true),
           FileManager.default.fileExists(atPath: bundled.appendingPathComponent(pages[0].file).path) {
            return bundled
        }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../docs/tutorials", isDirectory: true).standardizedFileURL
    }
}

struct HelpView: View {
    @Bindable var help = HelpModel.shared

    var body: some View {
        NavigationSplitView {
            List(HelpModel.pages, selection: $help.current) { page in
                Text(page.title).tag(page.file)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            HelpPage(file: help.current) { help.current = $0 }
        }
        .frame(minWidth: 820, minHeight: 600)
    }
}

/// One tutorial rendered from its Markdown. Links to other tutorials stay in the window; web links
/// open in the browser.
struct HelpPage: NSViewRepresentable {
    let file: String
    let open: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(open: open) }

    func makeNSView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.open = open
        guard context.coordinator.shown != file else { return }
        context.coordinator.shown = file
        let folder = HelpModel.folder
        let markdown = (try? String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8))
            ?? "# Not found\n\nThis tutorial isn't in the app. Try rebuilding it."
        // The page's own file URL as the base, so its images and links resolve next to it.
        web.loadHTMLString(Self.page(MarkdownHTML.render(markdown)), baseURL: folder.appendingPathComponent(file))
    }

    static func page(_ body: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <style>
        :root { color-scheme: light dark; --accent: #7A45C8; --pink: #E60060; }
        @media (prefers-color-scheme: dark) { :root { --accent: #B08AEB; --pink: #FF5EA1; } }
        body { font: 14px/1.55 -apple-system, system-ui; max-width: 760px; margin: 28px auto 60px; padding: 0 28px;
               background: transparent; }
        h1 { font-size: 28px; margin: 0 0 8px; color: var(--pink); }
        h2 { font-size: 19px; margin: 30px 0 6px; }
        h3 { font-size: 15px; margin: 22px 0 4px; }
        a { color: var(--accent); }
        code { font: 12.5px ui-monospace, Menlo; background: rgba(127,127,127,.15); padding: 1px 4px; border-radius: 4px; }
        blockquote { margin: 12px 0; padding: 4px 16px; border-left: 3px solid var(--accent);
                     background: rgba(127,127,127,.08); border-radius: 0 6px 6px 0; }
        figure { margin: 16px 0; }
        img { max-width: 100%; border-radius: 8px; box-shadow: 0 1px 6px rgba(0,0,0,.18); }
        table { border-collapse: collapse; margin: 12px 0; font-size: 13px; }
        th, td { border: 1px solid rgba(127,127,127,.3); padding: 5px 9px; text-align: left; vertical-align: top; }
        th { background: rgba(127,127,127,.1); }
        li { margin: 3px 0; }
        </style></head><body>
        \(body)
        </body></html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var open: (String) -> Void
        var shown: String?
        init(open: @escaping (String) -> Void) { self.open = open }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType == .linkActivated, let url = action.request.url else {
                decisionHandler(.allow); return
            }
            if url.isFileURL, url.pathExtension == "md" {
                let name = url.lastPathComponent
                if HelpModel.pages.contains(where: { $0.file == name }) {
                    open(name)
                } else {
                    // Another Markdown file, like the songbook example: open it in the default editor.
                    // In the app bundle the repo path doesn't exist, so fall back to Help/examples.
                    let bundled = HelpModel.folder.appendingPathComponent("examples/\(name)")
                    let file = FileManager.default.fileExists(atPath: url.path) ? url : bundled
                    if FileManager.default.fileExists(atPath: file.path) { NSWorkspace.shared.open(file) }
                }
                decisionHandler(.cancel)
            } else if url.isFileURL, url.fragment != nil {
                decisionHandler(.allow)
            } else {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
            }
        }
    }
}

/// Help menu: the tutorials replace the default "carryMEok Help" search item.
struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("carryMEok Help") { show(HelpModel.pages[0]) }
                .keyboardShortcut("?", modifiers: .command)
            Divider()
            ForEach(HelpModel.pages) { page in
                Button(page.title) { show(page) }
            }
        }
    }

    func show(_ page: HelpModel.Page) {
        HelpModel.shared.current = page.file
        openWindow(id: "help")
    }
}
