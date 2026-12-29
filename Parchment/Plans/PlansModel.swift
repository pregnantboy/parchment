import AppKit
import Observation
import ParchmentAgent
import ParchmentCore

/// What the windows show: the pages in `~/Parchment`, how their projects are arranged, the open
/// page, what changed on it since the user opened it, their comments, and the Claude Code
/// conversation behind it.
@Observable
final class PlansModel {
    private(set) var library: PageLibrary
    private var list: ProjectList
    /// Why the last change to the projects couldn't be saved.
    private(set) var projectsError: String?
    private(set) var hasLoaded = false
    private(set) var selection: URL?

    /// The line whose comment box is open.
    private(set) var openLine: FeaturePage.Line?
    var draft = ""
    /// A line to scroll to. The page clears it.
    var jumpTarget: FeaturePage.Line?
    /// Why the last comment couldn't be saved.
    private(set) var saveError: String?

    /// The conversation that keeps the open page, while there is one.
    var conversation: Mailbox.Conversation? { selection.flatMap { conversations[$0] } }
    var isWorkingOnOpenPage: Bool { entry.map(isWorking) ?? false }
    /// The conversation behind each page that has one.
    private(set) var conversations: [URL: Mailbox.Conversation] = [:]
    /// Where in Orca each page's conversation runs, or ran last.
    private(set) var orcaPlaces: [URL: Orca.Place] = [:]
    /// How far each comment on the open page has got.
    private(set) var statuses: [PlanComment.ID: Mailbox.Status] = [:]
    private(set) var isApproving = false

    private let mailbox: Mailbox
    private var store: CommentStore
    /// The page as the user last saw it in full, and the lines they have looked at since.
    private var baseline: FeaturePage?
    private var seenWords: Set<String> = []

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        library = PageLibrary(folder: PageLibrary.folder(home: home))
        list = ProjectList(file: ProjectList.file(home: home))
        store = CommentStore(file: CommentStore.file(home: home))
        mailbox = Mailbox(folder: Mailbox.folder(home: home), pages: PageLibrary.folder(home: home))
    }

    var entry: PageLibrary.Entry? { library.entry(at: selection) }
    private var page: FeaturePage? { entry?.page }

    // MARK: Following the files

    @ObservationIgnored private var lastLook = ContinuousClock.now - .seconds(1)

    /// Reads the folder every second for as long as a window is open. Claude's saves replace
    /// the file, and projects come and go, so looking again is simpler than watching each folder.
    func watch() async {
        while !Task.isCancelled {
            // Both windows may be open, and one of them looking is enough.
            guard ContinuousClock.now - lastLook > .milliseconds(900) else {
                try? await Task.sleep(for: .milliseconds(200))
                continue
            }
            lastLook = .now
            if let updated = await Self.refreshed(library) { apply(updated) }
            if !hasLoaded {
                hasLoaded = true
                openFirstPage()
            }
            readMail()
            ClaudeConnection.shared.refresh()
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
        if let before, Self.isBlank(before) || before.isUnderReview != after.isUnderReview {
            // A plan's first words aren't changes, and approving it settles the ones it had.
            baseline = after
            seenWords = []
        }
        if let line = openLine, let before {
            // Lines above may have come or gone, so the open one is found again by its words.
            // One that was rewritten in place stays open.
            let found = PlanComment("open", on: line, of: before)?.line(in: after)
            openLine = found ?? (after.text(of: line) == nil ? nil : line)
        }
    }

    private static func isBlank(_ page: FeaturePage) -> Bool {
        page.steps.isEmpty && (page.approach?.options ?? []).isEmpty
    }

    private func openFirstPage() {
        let last = UserDefaults.standard.string(forKey: PreferenceKey.lastPlan)
        let entry = library.entries.first { $0.url.path == last && !list.isHidden($0.project) }
            ?? openProjects.first?.entries.first
            ?? finished.first
        select(entry?.url)
    }

    func select(_ url: URL?) {
        guard url != selection else { return }
        selection = url
        readMail()
        baseline = page
        seenWords = []
        closeLine()
        if let url { UserDefaults.standard.set(url.path, forKey: PreferenceKey.lastPlan) }
    }

    // MARK: Projects

    /// All of them, in the user's order.
    var projects: [PageLibrary.Project] { list.arranged(library.projects) }

    /// The ones that show, each with the plans still under way.
    var openProjects: [PageLibrary.Project] {
        projects.compactMap { project in
            guard !list.isHidden(project.id) else { return nil }
            var project = project
            project.entries.removeAll { $0.page.status == .finished }
            return project.entries.isEmpty ? nil : project
        }
    }

    var finished: [PageLibrary.Entry] {
        library.entries.filter { $0.page.status == .finished && !list.isHidden($0.project) }
    }

    /// Whether there is anything to list.
    var hasPlans: Bool { library.entries.contains { !list.isHidden($0.project) } }

    func name(of project: PageLibrary.Project) -> String { list.name(of: project) }
    func projectName(of entry: PageLibrary.Entry) -> String { list.name(ofFolder: entry.project) }
    func isHidden(_ project: PageLibrary.Project) -> Bool { list.isHidden(project.id) }

    func rename(_ project: PageLibrary.Project, to name: String) {
        change { try $0.rename(project.id, to: name) }
    }

    func arrange(_ order: [String]) {
        change { try $0.arrange(order) }
    }

    func setHidden(_ isHidden: Bool, _ project: PageLibrary.Project) {
        change { try $0.setHidden(isHidden, project.id) }
        // The open page goes with its project, and comes back when nothing else is open.
        if selection == nil || entry?.project == project.id && isHidden { openFirstPage() }
    }

    /// Whether a Claude Code conversation still keeps one of its pages.
    func isKept(_ project: PageLibrary.Project) -> Bool {
        project.entries.contains { conversations[$0.url] != nil }
    }

    /// Puts its files in the Trash. Its comments stay, in case it's put back.
    func remove(_ project: PageLibrary.Project) throws {
        for file in library.files(of: project) where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.trashItem(at: file, resultingItemURL: nil)
        }
        change { try $0.removed(project.id) }
        library.refresh()
        if entry == nil { openFirstPage() }
    }

    func showInFinder(_ project: PageLibrary.Project) {
        NSWorkspace.shared.activateFileViewerSelecting(library.files(of: project))
    }

    private func change(_ body: (inout ProjectList) throws -> Void) {
        do {
            try body(&list)
            projectsError = nil
        } catch {
            // It still shows, but only until Parchment quits.
            projectsError = "Parchment couldn\u{2019}t save this. \(error.localizedDescription)"
        }
    }

    // MARK: Samples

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
        save {
            try store.add(comment, to: selection)
            // Without a conversation it waits here, to be sent or copied later.
            if conversation != nil { try mailbox.send(comment, on: page, at: selection) }
        }
        draft = ""
        readMail()
    }

    func remove(_ comment: PlanComment) {
        guard let selection else { return }
        save { try store.remove(comment.id, from: selection) }
        mailbox.forget(comment.id, on: selection)
        readMail()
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

    // MARK: Claude

    /// Whether Claude is at work on a page right now, which is when it moves.
    func isWorking(on entry: PageLibrary.Entry) -> Bool {
        conversations[entry.url]?.state == .working && entry.page.status != .finished
    }

    private func readMail() {
        let all = mailbox.allConversations(), pages = library.entries.map(\.url)
        let conversations = Dictionary(uniqueKeysWithValues: pages.compactMap { page in all.open(on: page).map { (page, $0) } })
        let orcaPlaces = Dictionary(uniqueKeysWithValues: pages.compactMap { page in all.place(of: page).map { (page, $0) } })
        let statuses = selection.map { mailbox.statuses(on: $0) } ?? [:]
        let isApproving = selection.map { mailbox.isApproving($0) } ?? false
        // Set only when they change, so the window isn't drawn again every second.
        if self.conversations != conversations { self.conversations = conversations }
        if self.orcaPlaces != orcaPlaces { self.orcaPlaces = orcaPlaces }
        if self.statuses != statuses { self.statuses = statuses }
        if self.isApproving != isApproving { self.isApproving = isApproving }
        // Claude had the comment and rewrote its line, so it's dealt with. The dot on the line says so.
        for comment in answeredComments {
            if case .received = statuses[comment.id] { remove(comment) }
        }
    }

    /// Comments on the page that never went to Claude, because no conversation was there.
    var unsentComments: [PlanComment] {
        openComments.filter { statuses[$0.id] == nil }
    }

    /// Comments to copy while there is no conversation to send them to: all that Claude never had.
    var commentsToCopy: [PlanComment] {
        openComments.filter { comment in
            if case .received = statuses[comment.id] { false } else { true }
        }
    }

    func sendComments() {
        guard let selection, let page else { return }
        save {
            for comment in unsentComments { try mailbox.send(comment, on: page, at: selection) }
        }
        readMail()
    }

    /// Claude is between turns or asking, and has had every comment.
    var canApprove: Bool {
        guard let conversation, conversation.state == .asking || conversation.state == .idle, !isApproving else { return false }
        return unsentComments.isEmpty && !statuses.values.contains(.sent)
    }

    func approve() {
        guard let selection, let entry else { return }
        save { try mailbox.approve(selection, as: entry.text) }
        readMail()
    }

    // MARK: Orca

    /// Set when Orca couldn't show a conversation, until the user has read why.
    private(set) var orcaProblem: OrcaProblem?
    var hasOrcaProblem: Bool {
        get { orcaProblem != nil }
        set { if !newValue { orcaProblem = nil } }
    }

    private var isOpeningOrca = false

    enum OrcaProblem {
        case missing, notFound
    }

    /// Whether a page's conversation is one Orca can show.
    func isInOrca(_ url: URL) -> Bool { orcaPlaces[url] != nil }

    /// Brings Orca to the front with the conversation's terminal in view.
    func openInOrca(_ url: URL) async {
        guard let place = orcaPlaces[url], !isOpeningOrca else { return }
        isOpeningOrca = true
        defer { isOpeningOrca = false }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Orca.bundleIdentifier).first
        guard let app = running?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: Orca.bundleIdentifier) else {
            return orcaProblem = .missing
        }
        // First, so the click does something at once.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        if await Orca(app: app).show(place, isStarting: running == nil) == nil { orcaProblem = .notFound }
    }

    /// Puts those comments on the clipboard as one message to paste into Claude.
    func copyComments() {
        guard let entry else { return }
        let path = (entry.url.path as NSString).abbreviatingWithTildeInPath
        copy(PlanComment.message(commentsToCopy, page: entry.page, path: path))
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: The file

    func showInFinder() {
        guard let selection else { return }
        NSWorkspace.shared.activateFileViewerSelecting([selection])
    }
}
