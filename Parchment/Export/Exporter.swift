import AppKit
import ParchmentCore
import UniformTypeIdentifiers
import WebKit

/// File > Export as HTML and Export as PDF: the document styled like Parchment's reading mode, in its
/// old-style serif, with comments as numbered notes at the end when asked for.
@MainActor
enum Exporter {
    enum Format {
        case html
        case pdf
    }

    static func export(_ controller: EditorController, as format: Format) {
        let name = controller.fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == .html ? .html : .pdf]
        panel.nameFieldStringValue = name + (format == .html ? ".html" : ".pdf")
        panel.canCreateDirectories = true
        let includeComments = NSButton(checkboxWithTitle: "Include comments as notes", target: nil, action: nil)
        includeComments.state = controller.annotations.annotations.threads.isEmpty ? .off : .on
        includeComments.isEnabled = !controller.annotations.annotations.threads.isEmpty
        panel.accessoryView = includeComments
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let page = html(title: name, text: controller.currentText, notes: includeComments.state == .on ? notes(for: controller) : [])
        switch format {
        case .html:
            do {
                try Data(page.utf8).write(to: url, options: .atomic)
            } catch {
                NSAlert(error: error).runModal()
            }
        case .pdf:
            PDFWriter.shared.write(page, baseURL: controller.fileURL?.deletingLastPathComponent(), to: url)
        }
    }

    /// Open comment threads as "quote: comment (who)" lines.
    private static func notes(for controller: EditorController) -> [String] {
        controller.annotations.annotations.threads.filter { !$0.isResolved }.map { thread in
            let comments = thread.comments.map { comment in
                let who = comment.author == .person ? "You" : "Claude"
                return "\(who): \(comment.body)"
            }.joined(separator: " \u{00B7} ")
            return "\u{201C}\(thread.anchor.quote.trimmingCharacters(in: .whitespacesAndNewlines))\u{201D}: \(comments)"
        }
    }

    static func html(title: String, text: MarkdownText, notes: [String]) -> String {
        var body = HTMLExport.body(of: text)
        if !notes.isEmpty {
            body += "<section class=\"notes\"><h2>Comments</h2><ol>\n"
            body += notes.map { "<li>\(HTMLExport.escape($0))</li>\n" }.joined()
            body += "</ol></section>\n"
        }
        return """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="generator" content="Parchment">
        <title>\(HTMLExport.escape(title))</title>
        <style>
        :root { --paper: #F7F3EA; --ink: #17130F; --muted: #6B6155; --accent: #C8441F; --rule: #E5DCCD; --code: #1C1814; --code-text: #EDE6DA; }
        @media (prefers-color-scheme: dark) { :root { --paper: #121110; --ink: #F3EDE3; --muted: #A39788; --accent: #FF7A4D; --rule: #2C2723; --code: #24201C; } }
        html { background: var(--paper); color: var(--ink); }
        body { font: 17px/1.55 "Iowan Old Style", "Palatino", Georgia, serif; max-width: 38em; margin: 3em auto; padding: 0 1.25em; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.2; margin: 1.6em 0 0.5em; }
        h1 { font-size: 2em; } h2 { font-size: 1.5em; } h3 { font-size: 1.2em; }
        a { color: var(--accent); }
        code { font: 0.88em ui-monospace, "SF Mono", Menlo, monospace; background: color-mix(in srgb, var(--accent) 11%, transparent); padding: 0.1em 0.3em; border-radius: 4px; }
        pre { background: var(--code); color: var(--code-text); padding: 1em 1.2em; border-radius: 10px; overflow-x: auto; }
        pre code { background: none; padding: 0; color: inherit; }
        blockquote { margin: 1em 0; padding-left: 1.1em; border-left: 3px solid var(--accent); color: var(--muted); }
        hr { border: none; border-top: 1px solid var(--rule); margin: 2em 0; }
        table { border-collapse: collapse; margin: 1em 0; }
        th, td { border-bottom: 1px solid var(--rule); padding: 0.35em 0.8em; text-align: left; }
        img { max-width: 100%; border-radius: 12px; }
        li.task { list-style: none; margin-left: -1.3em; }
        li.task-done { color: var(--muted); text-decoration: line-through; }
        li.task-blocked input, li.task-in-progress input { accent-color: var(--accent); }
        .notes { margin-top: 3em; font-size: 0.9em; color: var(--muted); border-top: 1px solid var(--rule); }
        @media print { html { background: white; } body { margin: 0; max-width: none; } pre { white-space: pre-wrap; } }
        </style></head>
        <body>
        \(body)</body></html>
        """
    }
}

/// Lays an HTML page out in a hidden web view and prints it to a paginated PDF.
@MainActor
private final class PDFWriter: NSObject, WKNavigationDelegate {
    static let shared = PDFWriter()

    private var webView: WKWebView?
    private var destination: URL?

    func write(_ html: String, baseURL: URL?, to url: URL) {
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 612, height: 792))
        view.navigationDelegate = self
        webView = view
        destination = url
        view.loadHTMLString(html, baseURL: baseURL)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let destination else { return }
        let info = NSPrintInfo()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destination
        info.topMargin = 54
        info.bottomMargin = 54
        info.leftMargin = 54
        info.rightMargin = 54
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = NSRect(x: 0, y: 0, width: 612, height: 792)
        if let window = NSApp.keyWindow {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
        self.webView = nil
        self.destination = nil
    }
}
