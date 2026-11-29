import AppKit
import Foundation
import Observation
import ParchmentAgent
import ParchmentCore

/// One per window. The editor engine reports text, selection and scroll changes here,
/// and the window views and menu commands read the derived state.
@Observable
final class EditorController {
    @ObservationIgnored weak var textView: ParchmentTextView?

    private(set) var stats: DocumentStats = .empty
    private(set) var selectionStats: DocumentStats?
    private(set) var headings: [OutlineHeading] = []
    private(set) var scrollProgress: Double = 0
    private(set) var isTyping = false
    /// The outline popover, used when the window is too narrow for the side panel.
    var isShowingOutline = false
    /// The timeline of what Claude has done, opened from the status pill.
    var isShowingAgentActivity = false
    /// Reading mode for this window: read-only, Markdown symbols hidden.
    var isReading = false
    /// Set by the window: whether it is wide enough for the outline side panel.
    var isOutlineSidebarAvailable = false {
        didSet {
            if isOutlineSidebarAvailable { isShowingOutline = false }
        }
    }

    /// Comments, suggestions and placeholders, kept in a hidden file beside the document.
    let annotations = AnnotationStore()
    /// Copies of the document from before each of Claude's changes.
    let history = SnapshotStore()
    /// The history sheet.
    var isShowingHistory = false
    /// The comment or suggestion picked in the panel, highlighted in the text.
    var selectedAnnotationID: String? {
        didSet { annotations.onDisplayChange?() }
    }
    /// A comment or suggestion being written in the panel, for the words selected when it began.
    var draft: AnnotationDraft?

    /// The plan's steps, whatever its format (see `PlanSteps`).
    private(set) var planSteps: [PlanStep] = []
    /// The end of the last change another program (Claude) made to the file, in the current text.
    private(set) var lastExternalEdit: Int?
    /// The window's file, set by the window.
    var fileURL: URL? {
        didSet {
            DocumentRegistry.shared.register(self)
            history.setFileURL(fileURL)
        }
    }
    /// Who last edited through Parchment's tools, and when; cleared after a quiet spell. Drives the
    /// in-text effects for Claude Desktop, which has no hook events.
    private(set) var claudeActivity: (author: AnnotationAuthor, date: Date)?
    @ObservationIgnored private var activityTask: Task<Void, Never>?

    private var caretLocation: Int?
    /// The heading at the top of the window, which reading mode highlights in the outline.
    private var readingHeadingID: OutlineHeading.ID?
    @ObservationIgnored private var topVisibleLocation: Int?

    @ObservationIgnored private var pendingText: MarkdownText?
    @ObservationIgnored private var pendingLines: [MarkdownLine] = []
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var typingTask: Task<Void, Never>?

    // MARK: Called by the editor engine

    func textDidChange(_ text: MarkdownText, lines: [MarkdownLine]) {
        pendingText = text
        pendingLines = lines

        isTyping = true
        typingTask?.cancel()
        typingTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            self?.isTyping = false
        }

        updateTask?.cancel()
        updateTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.flushPendingText()
        }
    }

    /// Called after the file changed on disk and the editor took over the change.
    func externalTextDidChange(_ change: TextChange) {
        lastExternalEdit = change.newRange.upperBound
    }

    func selectionDidChange(selectedText: String) {
        if selectedText.isEmpty {
            selectionStats = nil
        } else {
            selectionStats = DocumentStats(counting: selectedText)
        }
    }

    /// Optional: the engine may report the caret's UTF-16 offset to highlight the current heading.
    func caretDidMove(to location: Int) {
        guard caretLocation != location else { return }
        caretLocation = location
    }

    func scrollDidChange(progress: Double) {
        scrollProgress = min(max(progress, 0), 1)
    }

    /// The UTF-16 offset of the first character at the top of the window.
    func visibleTopDidChange(to location: Int?) {
        topVisibleLocation = location
        updateReadingHeading()
    }

    // MARK: Called by menus and views

    func perform(_ command: EditorCommand) {
        textView?.perform(command)
    }

    /// Shows or hides the side panel when the window is wide enough, the popover otherwise.
    func toggleOutline() {
        if isOutlineSidebarAvailable {
            let defaults = UserDefaults.standard
            let isShown = defaults.object(forKey: PreferenceKey.showsOutlineSidebar) as? Bool ?? true
            defaults.set(!isShown, forKey: PreferenceKey.showsOutlineSidebar)
        } else {
            isShowingOutline.toggle()
        }
    }

    func reveal(_ heading: OutlineHeading) {
        textView?.reveal(heading.range)
        isShowingOutline = false
    }

    /// The last heading at or before the caret, or while reading, at the top of the window.
    var currentHeadingID: OutlineHeading.ID? {
        if isReading { return readingHeadingID }
        guard let caret = caretLocation ?? textView?.selectedRange().location else { return nil }
        return headings.last { $0.range.location <= caret }?.id
    }

    // MARK: Claude

    /// Who is writing in this file when it changes on disk.
    var claudeAuthor: AnnotationAuthor { .claudeCode }

    /// Keeps Claude's version of lines the user was editing at the same time, as suggestions on the
    /// user's text (or, where the user deleted the lines, at the place they were).
    func addMergeConflicts(_ conflicts: [ThreeWayMerge.Conflict], in text: MarkdownText, author: AnnotationAuthor) {
        for conflict in conflicts {
            annotations.addSuggestion(
                range: conflict.range,
                in: text,
                replacement: conflict.theirs,
                author: author,
                origin: .mergeConflict,
                note: "You and Claude changed these lines at the same time. This is Claude\u{2019}s version."
            )
        }
        if !conflicts.isEmpty {
            showComments()
        }
    }

    var isFollowedByClaude: Bool {
        AgentMonitor.shared.session(following: fileURL) != nil
    }

    func stopFollowingClaude() {
        guard let fileURL else { return }
        AgentMonitor.shared.stopFollowing(fileURL)
    }

    // MARK: Private

    private func flushPendingText() {
        guard let text = pendingText else { return }
        pendingText = nil
        let string = String(decoding: text.units, as: UTF16.self)
        stats = DocumentStats(counting: string)
        headings = OutlineHeading.headings(in: pendingLines, text: text)
        planSteps = PlanSteps.steps(in: pendingLines, text: text)
        pendingLines = []
        updateReadingHeading()
    }

    private func updateReadingHeading() {
        guard let location = topVisibleLocation else { return }
        let id = headings.last { $0.range.location <= location }?.id
        if id != readingHeadingID {
            readingHeadingID = id
        }
    }

    // MARK: Comments and suggestions

    var showsComments: Bool {
        get { UserDefaults.standard.object(forKey: PreferenceKey.showsComments) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: PreferenceKey.showsComments) }
    }

    func showComments() {
        if !showsComments { showsComments = true }
    }

    /// The window's text right now.
    var currentText: MarkdownText {
        MarkdownText(textView?.string ?? "")
    }

    /// Starts a comment (or a suggested edit) on the selected words, or on the caret's line when
    /// nothing is selected, and opens the panel to write it.
    func beginDraft(_ kind: AnnotationDraft.Kind) {
        guard let textView else { return }
        let text = currentText
        var selection = textView.selectedRange()
        if selection.length == 0 {
            let line = text.lineRange(containing: selection.location)
            selection = NSRange(location: line.location, length: line.length)
        }
        guard selection.length > 0, NSMaxRange(selection) <= text.length else { return }
        let range = MarkdownRange(location: selection.location, length: selection.length)
        draft = AnnotationDraft(kind: kind, range: range, quote: text.string(in: range))
        showComments()
    }

    func submitDraft(body: String, toClaude: Bool) {
        guard let draft, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.kind == .suggestion else { return }
        let text = currentText
        let range = draft.range.upperBound <= text.length ? draft.range : MarkdownRange(location: min(draft.range.location, text.length), length: 0)
        switch draft.kind {
        case .comment:
            selectedAnnotationID = annotations.addThread(range: range, in: text, body: body, author: .person, toClaude: toClaude)
        case .suggestion:
            selectedAnnotationID = annotations.addSuggestion(
                range: range, in: text, replacement: body, author: .person, origin: .person, note: nil
            )
        }
        self.draft = nil
    }

    /// Puts the suggestion's text in place of its words, as one undoable edit.
    func accept(_ suggestionID: String) {
        guard let textView, let suggestion = annotations.annotations.suggestions.first(where: { $0.id == suggestionID }),
              let range = annotations.range(of: suggestionID), range.upperBound <= textView.string.utf16.count else { return }
        let end = range.location + suggestion.replacement.utf16.count
        textView.apply(TextEdit(range: range, replacement: suggestion.replacement, selection: MarkdownRange(location: end, length: 0)))
        annotations.removeSuggestion(suggestionID)
        if selectedAnnotationID == suggestionID { selectedAnnotationID = nil }
    }

    func reject(_ suggestionID: String) {
        annotations.removeSuggestion(suggestionID)
        if selectedAnnotationID == suggestionID { selectedAnnotationID = nil }
    }

    /// Selects a comment or suggestion and scrolls its words into view.
    func select(_ id: String) {
        selectedAnnotationID = id
        if let range = annotations.range(of: id) {
            textView?.reveal(range)
        }
    }

    /// A line to paste into Claude when it is not running, asking it to answer the comments.
    func copyPromptForClaude() {
        let name = fileURL?.lastPathComponent ?? "this document"
        let path = fileURL?.path ?? name
        let prompt = "Answer my Parchment comments in \(name) (\(path)): use Parchment's list_comments and reply_to_comment tools, and make the changes they ask for."
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
    }

    // MARK: Claude through Parchment's tools

    var isClaudeActive: Bool { claudeActivity != nil }

    /// What the text view shows while Claude edits through the tools and no Claude Code session follows.
    func toolPresence(follows: Bool) -> AgentPresence? {
        guard let activity = claudeActivity else { return nil }
        return AgentPresence(
            isWorking: true,
            lastEditor: activity.author == .claudeDesktop ? "Claude" : AgentSession.mainAgentName,
            currentSteps: [],
            follows: follows
        )
    }

    func noteClaudeActivity(_ author: AnnotationAuthor) {
        claudeActivity = (author, Date())
        if let textView, textView.agentPresence == nil {
            let follows = UserDefaults.standard.object(forKey: PreferenceKey.followClaude) as? Bool ?? true
            textView.agentPresence = toolPresence(follows: follows)
        }
        activityTask?.cancel()
        activityTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            self?.claudeActivity = nil
        }
    }

    private func recordBeforeClaude(_ author: AnnotationAuthor) {
        history.record(textView?.string ?? "", label: author == .claudeDesktop ? "Claude\u{2019}s edit" : "Claude Code\u{2019}s edit")
    }

    /// Puts an earlier version back as one undoable change, keeping a copy of the current text first.
    func restore(_ text: String) {
        guard let textView else { return }
        history.record(textView.string, label: "restoring an earlier version")
        textView.applyExternalText(text, registersUndo: true, actionName: "Restore Version")
    }

    /// Where `quote` is in the text, for tools that name their place by quoting it.
    func find(_ quote: String, nth: Int?) throws -> MarkdownRange {
        switch QuotedEdit(find: quote, nth: nth, action: .insertBefore("")).change(in: currentText) {
        case .failure(let failure):
            throw ToolFailure(failure.description)
        case .success(let result):
            return MarkdownRange(location: result.change.oldRange.location, length: quote.utf16.count)
        }
    }

    /// Applies Claude's quoted edits to the live text as one undoable step that types in, or, when the
    /// user reviews Claude's edits first, turns each into a suggestion.
    func applyClaudeEdits(_ edits: [QuotedEdit], author: AnnotationAuthor) throws -> String {
        guard let textView else { throw ToolFailure("The window is not ready yet. Try again.") }
        let text = currentText
        if UserDefaults.standard.bool(forKey: PreferenceKey.claudeEditsAsSuggestions) {
            var count = 0
            for (index, edit) in edits.enumerated() {
                switch edit.change(in: text) {
                case .failure(let failure):
                    throw ToolFailure("Edit \(index + 1): \(failure)")
                case .success(let result):
                    annotations.addSuggestion(
                        range: result.change.oldRange, in: text, replacement: result.inserted,
                        author: author, origin: .mcp, note: nil
                    )
                    count += 1
                }
            }
            showComments()
            noteClaudeActivity(author)
            return "The user reviews Claude\u{2019}s edits before they go in: \(count) suggestion\(count == 1 ? " is" : "s are") waiting for them to accept or reject."
        }
        switch QuotedEdit.apply(edits, to: text) {
        case .failure(let failure):
            throw ToolFailure(failure.description)
        case .success(let result):
            noteClaudeActivity(author)
            recordBeforeClaude(author)
            textView.applyExternalText(String(decoding: result.text.units, as: UTF16.self), registersUndo: true)
            return Self.summary(of: result.changes, in: result.text)
        }
    }

    /// "Applied 2 edits." plus the text around each, so Claude can chain edits without reading again.
    private static func summary(of changes: [TextChange], in text: MarkdownText) -> String {
        var lines = ["Applied \(changes.count) edit\(changes.count == 1 ? "" : "s")."]
        for (index, change) in changes.enumerated().prefix(3) {
            var start = change.newRange.location
            var end = change.newRange.upperBound
            for later in changes.dropFirst(index + 1) {
                start = later.map(start)
                end = later.map(end)
            }
            let from = max(0, start - 80)
            let to = min(text.length, end + 80)
            guard from <= to else { continue }
            lines.append("Around edit \(index + 1):\n\u{2026}\(text.string(in: MarkdownRange(location: from, length: to - from)))\u{2026}")
        }
        return lines.joined(separator: "\n\n")
    }

    /// Adds a blank line after the line holding `after` (or at the end) and a placeholder on it.
    func addClaudePlaceholder(intent: String, after: String?, nth: Int?, author: AnnotationAuthor) throws -> String {
        guard let textView else { throw ToolFailure("The window is not ready yet. Try again.") }
        let text = currentText
        let units = text.units
        var insertAt = units.count
        var insertion = "\n"
        var location = units.count
        if let after {
            var end = try find(after, nth: nth).upperBound
            while end < units.count, units[end] != 10 { end += 1 }
            if end < units.count {
                insertAt = end + 1
                location = end + 1
            } else {
                insertion = "\n\n"
                location = units.count + 1
            }
        } else if let last = units.last, last != 10 {
            insertion = "\n\n"
            location = units.count + 1
        }
        var newUnits = units
        newUnits.insert(contentsOf: Array(insertion.utf16), at: insertAt)
        noteClaudeActivity(author)
        recordBeforeClaude(author)
        textView.applyExternalText(String(decoding: newUnits, as: UTF16.self), registersUndo: true)
        let id = annotations.addPlaceholder(at: location, in: currentText, intent: intent, author: author)
        return "Placeholder \(id) added. Fill it with fill_placeholder."
    }

    /// Writes Markdown on a placeholder's blank line and removes the placeholder.
    func fillClaudePlaceholder(id: String, markdown: String, author: AnnotationAuthor) throws -> String {
        guard let textView else { throw ToolFailure("The window is not ready yet. Try again.") }
        guard annotations.annotations.placeholders.contains(where: { $0.id == id }) else {
            throw ToolFailure("No placeholder \(id). read_document with with_annotations lists them.")
        }
        guard let position = annotations.range(of: id) else {
            annotations.removePlaceholder(id)
            throw ToolFailure("The placeholder\u{2019}s place was deleted. Use edit_document instead.")
        }
        let text = currentText
        let line = text.lineRange(containing: min(position.location, text.length))
        let isBlank = text.string(in: line).allSatisfy(\.isWhitespace)
        var body = markdown
        while body.hasSuffix("\n") { body.removeLast() }
        var units = text.units
        if isBlank {
            units.replaceSubrange(line.range, with: Array(body.utf16))
        } else {
            // The user typed there: put Claude's text on its own line above.
            units.insert(contentsOf: Array((body + "\n").utf16), at: line.location)
        }
        annotations.removePlaceholder(id)
        noteClaudeActivity(author)
        recordBeforeClaude(author)
        textView.applyExternalText(String(decoding: units, as: UTF16.self), registersUndo: true)
        return "Placeholder filled."
    }
}

/// A comment or suggestion being written in the panel.
struct AnnotationDraft: Equatable {
    enum Kind { case comment, suggestion }
    var kind: Kind
    var range: MarkdownRange
    var quote: String
}
