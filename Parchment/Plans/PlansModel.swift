import AppKit
import Observation
import ParchmentAgent
import ParchmentCore

/// What the Plans window shows: the pages in `~/Parchment`, the open one, what changed on it
/// since the user opened it, and their comments.
@Observable
final class PlansModel {
    private(set) var library: PageLibrary
    private(set) var hasLoaded = false
    private(set) var selection: URL?

    /// The line whose comment box is open.
    private(set) var openLine: FeaturePage.Line?
    var draft = ""
    /// A line to scroll to. The page clears it.
    var jumpTarget: FeaturePage.Line?
    /// Why the last comment couldn't be saved.
    private(set) var saveError: String?

    private var store: CommentStore
    /// The page as the user last saw it in full, and the lines they have looked at since.
    private var baseline: FeaturePage?
    private var seenWords: Set<String> = []

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        library = PageLibrary(folder: PageLibrary.folder(home: home))
        store = CommentStore(file: CommentStore.file(home: home))
    }

    var entry: PageLibrary.Entry? { library.entry(at: selection) }
    private var page: FeaturePage? { entry?.page }

    // MARK: Following the files

    /// Reads the folder every second for as long as the window is open. Claude's saves replace
    /// the file, and projects come and go, so looking again is simpler than watching each folder.
    func watch() async {
        while !Task.isCancelled {
            if let updated = await Self.refreshed(library) { apply(updated) }
            if !hasLoaded {
                hasLoaded = true
                openFirstPage()
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    @concurrent
    private nonisolated static func refreshed(_ library: PageLibrary) async -> PageLibrary? {
        var library = library
        return library.refresh() ? library : nil
    }

    private func apply(_ updated: PageLibrary) {
        let before = page
        let wasEmpty = library.entries.isEmpty
        library = updated
        if wasEmpty && hasLoaded { return openFirstPage() }
        guard let after = page else {
            // The open page was deleted or renamed.
            if selection != nil { select(nil) }
            return
        }
        if let line = openLine, let before {
            // Lines above may have come or gone, so the open one is found again by its words.
            // One that was rewritten in place stays open.
            let found = PlanComment("open", on: line, of: before)?.line(in: after)
            openLine = found ?? (after.text(of: line) == nil ? nil : line)
        }
    }

    private func openFirstPage() {
        let last = UserDefaults.standard.string(forKey: PreferenceKey.lastPlan)
        let entry = library.entries.first { $0.url.path == last } ?? library.projects.first?.entries.first ?? library.finished.first
        select(entry?.url)
    }

    func select(_ url: URL?) {
        guard url != selection else { return }
        selection = url
        baseline = page
        seenWords = []
        closeLine()
        if let url { UserDefaults.standard.set(url.path, forKey: PreferenceKey.lastPlan) }
    }

    /// Why the samples couldn't be added.
    private(set) var samplesError: String?

    func addSamples() {
        do {
            try SamplePlans.add(to: library.folder)
            samplesError = nil
        } catch {
            samplesError = "Parchment couldn\u{2019}t add the samples. \(error.localizedDescription)"
        }
    }

    // MARK: Changed lines

    /// Lines Claude rewrote since the user opened the page, until they click them.
    var changedLines: Set<FeaturePage.Line> {
        guard let page, let baseline else { return [] }
        return page.linesChanged(since: baseline).filter { line in
            page.text(of: line).map { !seenWords.contains($0) } ?? false
        }
    }

    func jumpToChange() {
        guard let page else { return }
        let changed = changedLines
        // From the top of the page down: the comparison, then the steps.
        for option in (page.approach?.options ?? []).indices {
            if changed.contains(.option(option)) { return jumpTarget = .option(option) }
            for criterion in (page.approach?.criteria ?? []).indices where changed.contains(.cell(option: option, criterion: criterion)) {
                return jumpTarget = .cell(option: option, criterion: criterion)
            }
        }
        jumpTarget = page.steps.indices.first { changed.contains(.step($0)) }.map { .step($0) }
    }

    // MARK: Comments

    func toggle(_ line: FeaturePage.Line) {
        if openLine == line { return closeLine() }
        if let words = page?.text(of: line) { seenWords.insert(words) }
        openLine = line
        draft = ""
        saveError = nil
    }

    func closeLine() {
        openLine = nil
        draft = ""
        saveError = nil
    }

    /// Comments whose line is still on the page as it was.
    var openComments: [PlanComment] {
        guard let page else { return [] }
        return comments.filter { $0.line(in: page) != nil }
    }

    /// Comments whose line Claude has since rewritten or removed.
    var answeredComments: [PlanComment] {
        guard let page else { return [] }
        return comments.filter { $0.line(in: page) == nil }
    }

    func comments(on line: FeaturePage.Line) -> [PlanComment] {
        guard let page else { return [] }
        return comments.filter { $0.line(in: page) == line }
    }

    private var comments: [PlanComment] { selection.map { store[$0] } ?? [] }

    func addComment(_ text: String) {
        guard let selection, let page, let openLine, let comment = PlanComment(text, on: openLine, of: page) else { return }
        save { try store.add(comment, to: selection) }
        draft = ""
    }

    func remove(_ comment: PlanComment) {
        guard let selection else { return }
        save { try store.remove(comment.id, from: selection) }
    }

    private func save(_ change: () throws -> Void) {
        do {
            try change()
            saveError = nil
        } catch {
            // It still shows, but only until Parchment quits.
            saveError = "Parchment couldn\u{2019}t save this. \(error.localizedDescription)"
        }
    }

    /// Puts every open comment on the clipboard as one message to paste into Claude.
    func copyComments() {
        guard let entry else { return }
        let path = (entry.url.path as NSString).abbreviatingWithTildeInPath
        copy(PlanComment.message(openComments, page: entry.page, path: path))
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: The file

    func openAsMarkdown() {
        guard let selection else { return }
        Task { _ = try? await NSDocumentController.shared.openDocument(withContentsOf: selection, display: true) }
    }

    func showInFinder() {
        guard let selection else { return }
        NSWorkspace.shared.activateFileViewerSelecting([selection])
    }
}
