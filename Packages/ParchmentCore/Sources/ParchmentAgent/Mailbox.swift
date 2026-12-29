import Foundation
import ParchmentCore

/// The folder Parchment and its Claude Code plugin leave notes for each other in. `page.py`, in
/// the plugin, describes the files.
public struct Mailbox: Sendable {
    /// A Claude Code conversation that keeps a page.
    public struct Conversation: Equatable, Sendable {
        public enum State: String, Decodable, Sendable {
            case working
            /// Said to be working, but silent for so long that it may not be: the Mac slept, or it hangs.
            case quiet
            /// Asked something in the terminal, like a permission. Its answer only shows once Claude goes on.
            case permission
            /// Between turns. A comment wakes it.
            case idle
            /// Waiting for an answer about the plan.
            case asking
            /// Interrupted. It gets nothing until the user writes to it again.
            case stopped
            case ended
        }

        public var state: State
    }

    /// Where a comment has got to.
    public enum Status: Equatable, Sendable {
        /// Claude hasn't had it yet.
        case sent
        /// Claude has it, and has said this about it.
        case received(reply: String?)
    }

    fileprivate struct Session: Decodable, Sendable {
        var page: String
        var state: Conversation.State
        var pid: Int32
        var at: Double
        var cwd: String?
        var orca: Orca?

        struct Orca: Decodable, Sendable {
            var terminal: String?
            var pane: String?
            var worktree: String?
        }
    }

    private struct Message: Codable {
        enum Kind: String, Codable {
            case comment, approve
        }

        var id: String
        var kind: Kind
        var text: String?
        /// The page as the user approved it. If Claude has changed it since, the approval is off.
        var page: String?
        var at: Double
        var reply: String?
    }

    private let folder: URL
    private let pages: URL

    /// - Parameter pages: `~/Parchment`.
    public init(folder: URL, pages: URL) {
        self.folder = folder
        self.pages = pages
    }

    public static func folder(home: URL) -> URL {
        ClaudePlugin.supportFolder(home: home).appendingPathComponent("Claude", isDirectory: true)
    }

    // MARK: Reading

    /// The conversation to talk to about a page: the one asking about it, else the latest that is
    /// still open.
    public func conversation(on page: URL, now: Date = Date()) -> Conversation? {
        allConversations(now: now).open(on: page)
    }

    /// Every conversation that ever kept a page, as their files are now.
    public func allConversations(now: Date = Date()) -> Conversations {
        Conversations(files(in: folder.appendingPathComponent("sessions")).compactMap { decode(Session.self, at: $0) }, now: now)
    }

    /// Each conversation's file read once, to answer for many pages.
    public struct Conversations: Sendable {
        private let sessions: [String: [Session]]
        private let now: Date

        fileprivate init(_ sessions: [Session], now: Date) {
            self.sessions = Dictionary(grouping: sessions, by: \.page)
            self.now = now
        }

        public func open(on page: URL) -> Conversation? {
            guard let best = openSession(on: page) else { return nil }
            let isQuiet = best.state == .working && now.timeIntervalSince1970 - best.at > Mailbox.longestSilence
            return Conversation(state: isQuiet ? .quiet : best.state)
        }

        /// Where to find the page's conversation in Orca: the open one, else the latest, which may
        /// have left its terminal open. Nil when it ran somewhere else.
        public func place(of page: URL) -> Orca.Place? {
            let session = openSession(on: page) ?? sessions[Mailbox.realPath(page)]?.max { $0.at < $1.at }
            guard let session, let orca = session.orca else { return nil }
            return Orca.Place(terminal: orca.terminal, pane: orca.pane, worktree: orca.worktree, folder: session.cwd)
        }

        private func openSession(on page: URL) -> Session? {
            sessions[Mailbox.realPath(page)]?
                .filter { $0.state != .ended && Mailbox.isRunning($0.pid, since: $0.at) }
                .max { ($0.state == .asking ? 1 : 0, $0.at) < ($1.state == .asking ? 1 : 0, $1.at) }
        }
    }

    /// A working Claude is heard from after every tool it uses, its helpers' included. Commands
    /// stop after ten minutes unless they're told otherwise.
    static let longestSilence = 15.0 * 60

    /// What became of each comment on a page that was sent.
    public func statuses(on page: URL) -> [PlanComment.ID: Status] {
        var result: [PlanComment.ID: Status] = [:]
        for message in messages("taken", page) {
            if let id = UUID(uuidString: message.id) { result[id] = .received(reply: message.reply) }
        }
        for message in messages("outbox", page) where message.kind == .comment {
            if let id = UUID(uuidString: message.id) { result[id] = .sent }
        }
        return result
    }

    /// Whether an approval is still on its way.
    public func isApproving(_ page: URL) -> Bool {
        messages("outbox", page).contains { $0.kind == .approve }
    }

    // MARK: Sending

    public func send(_ comment: PlanComment, on page: FeaturePage, at url: URL, now: Date = Date()) throws {
        try post(Message(id: comment.id.uuidString, kind: .comment, text: comment.described(in: page), at: now.timeIntervalSince1970), url)
    }

    public func approve(_ page: URL, as text: String, now: Date = Date()) throws {
        try post(Message(id: UUID().uuidString, kind: .approve, page: text, at: now.timeIntervalSince1970), page)
    }

    /// Takes a comment back, or forgets one that was dealt with.
    public func forget(_ id: PlanComment.ID, on page: URL) {
        for box in ["outbox", "taken"] {
            try? FileManager.default.removeItem(at: self.box(box, page).appendingPathComponent("\(id.uuidString).json"))
        }
    }

    // MARK: Files

    /// One folder per page, named by its place in `~/Parchment`.
    private func box(_ name: String, _ page: URL) -> URL {
        let path = Self.realPath(page), root = Self.realPath(pages) + "/"
        let place = path.hasPrefix(root) ? String(path.dropFirst(root.count)) : path
        return folder.appendingPathComponent(name).appendingPathComponent(place.replacingOccurrences(of: "/", with: "~"), isDirectory: true)
    }

    private func post(_ message: Message, _ page: URL) throws {
        let outbox = box("outbox", page)
        try FileManager.default.createDirectory(at: outbox, withIntermediateDirectories: true)
        try JSONEncoder().encode(message).write(to: outbox.appendingPathComponent("\(message.id).json"), options: .atomic)
    }

    private func messages(_ box: String, _ page: URL) -> [Message] {
        files(in: self.box(box, page)).compactMap { decode(Message.self, at: $0) }
    }

    private func files(in folder: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.map { folder.appendingPathComponent($0) }
    }

    private func decode<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// The path as `page.py` writes it. Foundation's own way leaves out a leading `/private` on a
    /// Mac, and Python's doesn't. A page that is gone still has its folder's path.
    fileprivate static func realPath(_ url: URL) -> String {
        if let path = resolved(url.path) { return path }
        return (resolved(url.deletingLastPathComponent().path) ?? url.deletingLastPathComponent().path) + "/" + url.lastPathComponent
    }

    private static func resolved(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    /// Whether the terminal's claude is still there. One that crashed never said it ended, and its
    /// number may since have gone to a program that started later.
    fileprivate static func isRunning(_ pid: Int32, since time: Double) -> Bool {
        guard pid > 0, kill(pid, 0) == 0 || errno == EPERM else { return false }
        return startTime(of: pid).map { $0 < time + 1 } ?? true
    }

    private static func startTime(of pid: Int32) -> Double? {
        #if canImport(Darwin)
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_starttime
        return Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        #else
        return nil
        #endif
    }
}
