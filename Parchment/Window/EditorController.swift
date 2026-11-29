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
    var fileURL: URL?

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
}

/// A comment or suggestion being written in the panel.
struct AnnotationDraft: Equatable {
    enum Kind { case comment, suggestion }
    var kind: Kind
    var range: MarkdownRange
    var quote: String
}
