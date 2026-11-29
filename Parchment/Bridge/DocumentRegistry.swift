import AppKit

/// The open document windows by file, so Claude's tool calls find the window showing a file.
final class DocumentRegistry {
    static let shared = DocumentRegistry()

    private final class Entry {
        weak var controller: EditorController?
        init(_ controller: EditorController) { self.controller = controller }
    }

    private var entries: [ObjectIdentifier: Entry] = [:]

    private init() {}

    func register(_ controller: EditorController) {
        entries[ObjectIdentifier(controller)] = Entry(controller)
        entries = entries.filter { $0.value.controller != nil }
    }

    /// Windows with a file and a live editor.
    var controllers: [EditorController] {
        entries.values.compactMap(\.controller).filter { $0.fileURL != nil && $0.textView != nil }
    }

    func controller(for url: URL) -> EditorController? {
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        return controllers.first { $0.fileURL?.standardizedFileURL.resolvingSymlinksInPath() == target }
    }

    /// The window for `url`, opening the file first when no window shows it. Waits up to 5 seconds
    /// for the window's editor to be ready.
    func openController(for url: URL) async throws -> EditorController {
        if let controller = controller(for: url) { return controller }
        _ = try await NSDocumentController.shared.openDocument(withContentsOf: url, display: true)
        for _ in 0..<100 {
            if let controller = controller(for: url) { return controller }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ToolFailure("Parchment opened \(url.path) but its window did not appear in time. Try again.")
    }
}

/// A tool call that could not be done, with a message for Claude.
struct ToolFailure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
