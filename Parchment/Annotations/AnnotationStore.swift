import Foundation
import Observation
import ParchmentCore

/// One document's comments, suggestions and placeholders, kept in a hidden sidecar file next to it
/// (`plan.md` → `.plan.md.parchment`), so the Markdown itself stays plain.
///
/// Each item is anchored by a quote of its words. While the window is open, an `AnchorTracker` moves
/// the live ranges through every edit; saving recaptures each anchor from its range, so the quote and
/// its context follow the text as it changes.
@Observable
final class AnnotationStore {
    private(set) var annotations: DocumentAnnotations
    /// The sidecar was written by a newer Parchment: shown, never written.
    private(set) var isReadOnly = false
    /// Bumped when anchored ranges move, at most a few times a second, so views that show positions
    /// can refresh without observing every keystroke.
    private(set) var rangesRevision = 0

    @ObservationIgnored private var tracker = AnchorTracker<String>()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var revisionTask: Task<Void, Never>?
    @ObservationIgnored private var lastWritten: Data?
    @ObservationIgnored private(set) var fileURL: URL?
    /// The window's current text, for recapturing anchors when saving.
    @ObservationIgnored var currentText: () -> MarkdownText = { MarkdownText("") }
    /// Called after ranges or items change, so the text view redraws highlights.
    @ObservationIgnored var onDisplayChange: (() -> Void)?

    init() {
        annotations = DocumentAnnotations(documentID: UUID().uuidString)
    }

    // MARK: Ranges

    /// Where an item's words are now, or `nil` when they are gone (detached) or it is unknown.
    func range(of id: String) -> MarkdownRange? {
        tracker.ranges[id]
    }

    func isDetached(_ id: String) -> Bool {
        tracker.detached.contains(id)
    }

    var allRanges: [String: MarkdownRange] { tracker.ranges }

    /// Moves every anchored range through an edit, as it happens.
    func apply(_ change: TextChange) {
        guard !tracker.ranges.isEmpty else { return }
        tracker.apply(change)
        rangesDidMove()
        scheduleSave()
    }

    /// Finds every anchor again in a text that was replaced wholesale (opened, reverted).
    func resolve(in text: MarkdownText) {
        tracker.resolve(anchorsByID(), in: text)
        rangesDidMove()
    }

    // MARK: Loading and saving

    /// The sidecar next to `url`.
    static func sidecarURL(for url: URL) -> URL {
        url.deletingLastPathComponent()
            .appendingPathComponent(DocumentAnnotations.sidecarName(forFileName: url.lastPathComponent))
    }

    /// Points the store at the window's file. A new file reads its sidecar. A file that was renamed or
    /// moved (Save As, Move To) takes the sidecar along.
    func setFileURL(_ url: URL?, text: MarkdownText) {
        let old = fileURL
        guard url != old else { return }
        fileURL = url
        guard let url else { return }
        let destination = Self.sidecarURL(for: url)
        let manager = FileManager.default
        if let old, !annotations.isEmpty || manager.fileExists(atPath: Self.sidecarURL(for: old).path) {
            // The same document under a new name: keep what is in memory and move the old sidecar.
            let source = Self.sidecarURL(for: old)
            if manager.fileExists(atPath: source.path), !manager.fileExists(atPath: destination.path) {
                try? manager.moveItem(at: source, to: destination)
            }
            lastWritten = nil
            scheduleSave()
            return
        }
        load(from: destination, text: text)
    }

    private func load(from sidecar: URL, text: MarkdownText) {
        isReadOnly = false
        guard let data = try? Data(contentsOf: sidecar) else {
            annotations = DocumentAnnotations(documentID: UUID().uuidString)
            tracker = AnchorTracker()
            lastWritten = nil
            rangesDidMove()
            return
        }
        do {
            annotations = try JSONDecoder().decode(DocumentAnnotations.self, from: data)
            lastWritten = data
        } catch DocumentAnnotations.DecodingFailure.newerVersion {
            // Leave it untouched; show nothing rather than half of it.
            isReadOnly = true
            annotations = DocumentAnnotations(documentID: UUID().uuidString)
        } catch {
            // Unreadable: set it aside so nothing is lost, and start afresh.
            let broken = sidecar.appendingPathExtension("broken")
            try? FileManager.default.removeItem(at: broken)
            try? FileManager.default.moveItem(at: sidecar, to: broken)
            annotations = DocumentAnnotations(documentID: UUID().uuidString)
            lastWritten = nil
        }
        resolve(in: text)
    }

    /// Writes the sidecar a moment after the last change, or removes it once nothing is left in it.
    func scheduleSave() {
        guard !isReadOnly, fileURL != nil else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        guard !isReadOnly, let url = fileURL else { return }
        let sidecar = Self.sidecarURL(for: url)
        let manager = FileManager.default
        let snapshot = refreshedAnnotations()
        if snapshot.isEmpty {
            if manager.fileExists(atPath: sidecar.path) {
                try? manager.removeItem(at: sidecar)
            }
            lastWritten = nil
            return
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot), data != lastWritten else { return }
        do {
            try data.write(to: sidecar, options: .atomic)
            lastWritten = data
        } catch {
            // A read-only folder: annotations stay in memory for this session.
        }
    }

    /// The annotations with every anchor taken afresh from its live range.
    private func refreshedAnnotations() -> DocumentAnnotations {
        let text = currentText()
        var snapshot = annotations
        func fresh(_ id: String, _ anchor: TextAnchor) -> TextAnchor {
            guard let range = tracker.ranges[id], range.upperBound <= text.length else { return anchor }
            return TextAnchor(range: range, in: text)
        }
        for index in snapshot.threads.indices {
            snapshot.threads[index].anchor = fresh(snapshot.threads[index].id, snapshot.threads[index].anchor)
        }
        for index in snapshot.suggestions.indices {
            snapshot.suggestions[index].anchor = fresh(snapshot.suggestions[index].id, snapshot.suggestions[index].anchor)
        }
        for index in snapshot.placeholders.indices {
            snapshot.placeholders[index].anchor = fresh(snapshot.placeholders[index].id, snapshot.placeholders[index].anchor)
        }
        annotations = snapshot
        return snapshot
    }

    // MARK: Threads

    @discardableResult
    func addThread(range: MarkdownRange, in text: MarkdownText, body: String, author: AnnotationAuthor, toClaude: Bool) -> String {
        let id = UUID().uuidString
        annotations.threads.append(CommentThread(
            id: id,
            anchor: TextAnchor(range: range, in: text),
            comments: [Comment(id: UUID().uuidString, author: author, body: body, createdAt: Self.now)],
            toClaude: toClaude
        ))
        tracker.track(id, range: range)
        itemsDidChange()
        return id
    }

    func reply(to threadID: String, body: String, author: AnnotationAuthor, resolve: Bool = false) {
        guard let index = annotations.threads.firstIndex(where: { $0.id == threadID }) else { return }
        annotations.threads[index].comments.append(Comment(id: UUID().uuidString, author: author, body: body, createdAt: Self.now))
        if resolve { annotations.threads[index].isResolved = true }
        itemsDidChange()
    }

    func setResolved(_ threadID: String, _ resolved: Bool) {
        guard let index = annotations.threads.firstIndex(where: { $0.id == threadID }) else { return }
        annotations.threads[index].isResolved = resolved
        itemsDidChange()
    }

    func setToClaude(_ threadID: String, _ toClaude: Bool) {
        guard let index = annotations.threads.firstIndex(where: { $0.id == threadID }) else { return }
        annotations.threads[index].toClaude = toClaude
        itemsDidChange()
    }

    func deleteThread(_ threadID: String) {
        annotations.threads.removeAll { $0.id == threadID }
        tracker.remove(threadID)
        itemsDidChange()
    }

    func deleteComment(_ commentID: String, in threadID: String) {
        guard let index = annotations.threads.firstIndex(where: { $0.id == threadID }) else { return }
        annotations.threads[index].comments.removeAll { $0.id == commentID }
        if annotations.threads[index].comments.isEmpty {
            deleteThread(threadID)
        } else {
            itemsDidChange()
        }
    }

    // MARK: Suggestions

    @discardableResult
    func addSuggestion(
        range: MarkdownRange,
        in text: MarkdownText,
        replacement: String,
        author: AnnotationAuthor,
        origin: Suggestion.Origin,
        note: String?
    ) -> String {
        let id = UUID().uuidString
        annotations.suggestions.append(Suggestion(
            id: id,
            anchor: TextAnchor(range: range, in: text),
            replacement: replacement,
            author: author,
            origin: origin,
            note: note,
            createdAt: Self.now
        ))
        tracker.track(id, range: range)
        itemsDidChange()
        return id
    }

    func removeSuggestion(_ id: String) {
        annotations.suggestions.removeAll { $0.id == id }
        tracker.remove(id)
        itemsDidChange()
    }

    // MARK: Placeholders

    @discardableResult
    func addPlaceholder(at location: Int, in text: MarkdownText, intent: String, author: AnnotationAuthor) -> String {
        let id = UUID().uuidString
        let range = MarkdownRange(location: location, length: 0)
        annotations.placeholders.append(Placeholder(id: id, anchor: TextAnchor(range: range, in: text), intent: intent, author: author))
        tracker.track(id, range: range)
        itemsDidChange()
        return id
    }

    func removePlaceholder(_ id: String) {
        annotations.placeholders.removeAll { $0.id == id }
        tracker.remove(id)
        itemsDidChange()
    }

    // MARK: Private

    private static var now: Double { Date().timeIntervalSince1970 }

    private func anchorsByID() -> [String: TextAnchor] {
        var anchors: [String: TextAnchor] = [:]
        for thread in annotations.threads { anchors[thread.id] = thread.anchor }
        for suggestion in annotations.suggestions { anchors[suggestion.id] = suggestion.anchor }
        for placeholder in annotations.placeholders { anchors[placeholder.id] = placeholder.anchor }
        return anchors
    }

    /// Posted when comments, suggestions or placeholders change in any document.
    static let didChange = Notification.Name("ParchmentAnnotationsDidChange")

    private func itemsDidChange() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
        onDisplayChange?()
        bumpRevision()
        scheduleSave()
    }

    private func rangesDidMove() {
        onDisplayChange?()
        guard revisionTask == nil else { return }
        revisionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            self?.revisionTask = nil
            self?.bumpRevision()
        }
    }

    private func bumpRevision() {
        rangesRevision &+= 1
    }
}
