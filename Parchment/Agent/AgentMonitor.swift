import AppKit
import Observation
import ParchmentAgent

/// Follows Claude Code sessions through the events Parchment's hook drops into its inbox folder,
/// opens the plans they write, and tells each window which session is working on its file.
@Observable
final class AgentMonitor {
    static let shared = AgentMonitor()

    private(set) var sessions: [String: AgentSession] = [:]
    /// The session working on each followed file. Keys are standardized file URLs.
    private(set) var followers: [URL: String] = [:]
    /// Whether Parchment's hook is in Claude Code's settings.
    private(set) var isConnected = false
    /// Connected by an older Parchment, whose hook misses events this version listens to
    /// (what Claude says, permission requests), or without Parchment's tools. Connecting again adds them.
    private(set) var needsUpdate = false
    /// Whether Parchment's tools are in Claude Desktop's config, pointing at this copy of Parchment.
    private(set) var isDesktopConnected = false
    /// In Claude Desktop's config, but pointing at a Parchment that moved.
    private(set) var desktopNeedsUpdate = false

    /// The plan window Parchment opened by itself for each session, so a newer plan can replace it.
    @ObservationIgnored private var autoOpened: [String: URL] = [:]
    /// Files the user chose to stop following. Claude editing them again doesn't re-attach them;
    /// a new plan written to them does.
    @ObservationIgnored private var detached: Set<URL> = []
    @ObservationIgnored private var inboxWatcher: DirectoryWatcher?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private let home = FileManager.default.homeDirectoryForCurrentUser

    private var inboxURL: URL { HookInstaller.inboxURL(home: home) }
    private var scriptURL: URL { HookInstaller.scriptURL(home: home) }
    /// Resolved, so a settings file that is a symlink into a dotfiles folder stays a symlink.
    private var settingsURL: URL { HookInstaller.settingsURL(home: home).resolvingSymlinksInPath() }
    private var memoryURL: URL { InstructionsInstaller.memoryURL(home: home).resolvingSymlinksInPath() }

    private init() {}

    // MARK: Lifecycle

    func start() {
        guard inboxWatcher == nil else { return }
        NotificationCenter.default.addObserver(forName: AnnotationStore.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshWaitingNotes()
            }
        }
        try? FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
        refreshConnection()
        inboxWatcher = DirectoryWatcher(url: inboxURL) { [weak self] in
            self?.readInbox()
        }
        // A safety net in case a folder change notification is missed.
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                self?.readInbox()
            }
        }
        readInbox()
    }

    // MARK: Windows

    /// The session working on the file at `url`, if any.
    func session(following url: URL?) -> AgentSession? {
        guard let url else { return nil }
        return followers[url.standardizedFileURL].flatMap { sessions[$0] }
    }

    /// Detaches the file from its session, so its window becomes an ordinary, editable document.
    func stopFollowing(_ url: URL) {
        let url = url.standardizedFileURL
        followers[url] = nil
        detached.insert(url)
    }

    // MARK: Events

    private func readInbox() {
        let events = EventInbox(directory: inboxURL).drain()
        guard !events.isEmpty else { return }
        for event in events {
            handle(event)
        }
        pruneSessions(now: Date())
        refreshWaitingNotes()
    }

    // MARK: Comments waiting for Claude

    /// Writes, for each Claude Code session, the note its Stop hook prints when comments in the files
    /// it works on wait for an answer, and removes notes that no longer apply.
    func refreshWaitingNotes() {
        var filesBySession: [String: [(path: String, count: Int)]] = [:]
        for controller in DocumentRegistry.shared.controllers {
            guard let url = controller.fileURL?.standardizedFileURL else { continue }
            let count = controller.annotations.annotations.threadsWaitingForClaude.count
            guard count > 0 else { continue }
            var ids: [String] = followers[url].map { [$0] } ?? []
            if ids.isEmpty {
                // Not followed: any running session working in a folder that holds the file.
                ids = sessions.values.filter { session in
                    guard session.status != .ended, let cwd = session.cwd else { return false }
                    return url.path.hasPrefix(cwd.hasSuffix("/") ? cwd : cwd + "/")
                }.map(\.id)
            }
            for id in ids {
                filesBySession[id, default: []].append((url.path, count))
            }
        }
        let manager = FileManager.default
        let directory = WaitingComments.directory(home: home)
        var keep: Set<String> = []
        for (id, files) in filesBySession {
            guard let file = WaitingComments.fileURL(sessionID: id, home: home),
                  let data = WaitingComments.hookOutput(files: files) else { continue }
            keep.insert(file.lastPathComponent)
            if (try? Data(contentsOf: file)) != data {
                try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
        }
        for name in (try? manager.contentsOfDirectory(atPath: directory.path)) ?? [] where !keep.contains(name) {
            try? manager.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private func handle(_ event: AgentEvent) {
        var session = sessions[event.sessionID] ?? AgentSession(id: event.sessionID, date: event.date)
        let effects = session.apply(event)
        sessions[event.sessionID] = session

        for effect in effects {
            switch effect {
            case .planChanged(let path):
                openPlan(URL(fileURLWithPath: path).standardizedFileURL, sessionID: session.id)
            case .fileEdited(let path, _):
                // Claude editing a Markdown file the user already has open makes it followed too.
                let url = URL(fileURLWithPath: path).standardizedFileURL
                guard followers[url] == nil, !detached.contains(url), PlanFileRule.isMarkdown(path: path),
                      NSDocumentController.shared.document(for: url) != nil else { continue }
                followers[url] = session.id
            }
        }
    }

    /// Forgets sessions that ended an hour ago, or went quiet for half a day, unless a window
    /// still follows them.
    private func pruneSessions(now: Date) {
        let followed = Set(followers.values)
        for (id, session) in sessions where !followed.contains(id) {
            let quiet = now.timeIntervalSince(session.lastEventDate)
            if (session.status == .ended && quiet > 60 * 60) || quiet > 12 * 60 * 60 {
                sessions[id] = nil
                autoOpened[id] = nil
            }
        }
    }

    /// Opens the session's plan in the background, replacing the plan window Parchment opened
    /// for the same session earlier.
    private func openPlan(_ url: URL, sessionID: String) {
        let documents = NSDocumentController.shared
        detached.remove(url)
        followers[url] = sessionID

        if let previous = autoOpened[sessionID], previous != url {
            autoOpened[sessionID] = nil
            if followers[previous] == sessionID {
                followers[previous] = nil
            }
            if let document = documents.document(for: previous), !document.isDocumentEdited {
                document.close()
            }
        }
        guard documents.document(for: url) == nil else { return }
        autoOpened[sessionID] = url

        let wasActive = NSApp.isActive
        Task {
            _ = try? await documents.openDocument(withContentsOf: url, display: true)
            // Opened in the background (often right after `open -g` launched Parchment): close the
            // blank page Parchment starts with, so only the plan shows.
            if !wasActive {
                for document in documents.documents where document.fileURL == nil && !document.isDocumentEdited {
                    document.close()
                }
            }
        }
    }

    // MARK: Connecting to Claude Code

    func refreshConnection() {
        let settings = try? Data(contentsOf: settingsURL)
        isConnected = HookInstaller.isInstalled(in: settings)
        let script = try? String(contentsOf: scriptURL, encoding: .utf8)
        let memory = try? String(contentsOf: memoryURL, encoding: .utf8)
        let tools = MCPConfigInstaller.installedCommand(in: try? Data(contentsOf: claudeCodeConfigURL))
        needsUpdate = isConnected && (
            !HookInstaller.isCurrent(in: settings)
                || script != HookInstaller.script
                || !InstructionsInstaller.isCurrent(in: memory)
                || tools != Self.helperPath
        )
        let desktop = MCPConfigInstaller.installedCommand(in: try? Data(contentsOf: desktopConfigURL))
        isDesktopConnected = desktop != nil
        desktopNeedsUpdate = desktop != nil && desktop != Self.helperPath
    }

    // MARK: Parchment's tools (MCP)

    /// The helper bundled in this copy of Parchment, which Claude starts to use its tools.
    static var helperPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/parchment-mcp").path
    }

    private var claudeCodeConfigURL: URL { MCPConfigInstaller.claudeCodeConfigURL(home: home).resolvingSymlinksInPath() }
    private var desktopConfigURL: URL { MCPConfigInstaller.claudeDesktopConfigURL(home: home).resolvingSymlinksInPath() }

    var desktopConfigPath: String {
        (MCPConfigInstaller.claudeDesktopConfigURL(home: home).path as NSString).abbreviatingWithTildeInPath
    }

    /// Claude Code's command line, when it is installed somewhere Parchment can find it.
    private var claudeCLI: URL? {
        MCPConfigInstaller.claudeCLICandidates(home: home).first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// How Parchment adds its tools to Claude Code, for the Connect dialog.
    var toolsInstallDescription: String {
        if let claudeCLI {
            return "\(claudeCLI.path) mcp add --scope user parchment -- \(Self.helperPath) --client claude-code"
        }
        let entry = MCPConfigInstaller.entry(helperPath: Self.helperPath, client: "claude-code", includeType: true)
        let json = (try? JSONSerialization.data(withJSONObject: ["mcpServers": ["parchment": entry]], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return "~/.claude.json\n\n" + String(decoding: json, as: UTF8.self)
    }

    /// Adds Parchment's tools to Claude Code at user scope: with its command line when found (which
    /// knows its own config), otherwise by adding the entry to `~/.claude.json` after a backup.
    private func installClaudeCodeTools() throws {
        if let claudeCLI {
            _ = runCLI(claudeCLI, ["mcp", "remove", "--scope", "user", MCPConfigInstaller.serverName])
            let status = runCLI(claudeCLI, ["mcp", "add", "--scope", "user", MCPConfigInstaller.serverName, "--", Self.helperPath, "--client", "claude-code"])
            if status == 0 { return }
        }
        let existing = try? Data(contentsOf: claudeCodeConfigURL)
        let entry = MCPConfigInstaller.entry(helperPath: Self.helperPath, client: "claude-code", includeType: true)
        let updated = try MCPConfigInstaller.installing(entry, into: existing)
        if let existing {
            try existing.write(to: claudeCodeConfigURL.deletingLastPathComponent().appendingPathComponent(".claude.json.parchment-backup"), options: .atomic)
        }
        try updated.write(to: claudeCodeConfigURL, options: .atomic)
    }

    private func removeClaudeCodeTools() {
        if let claudeCLI, runCLI(claudeCLI, ["mcp", "remove", "--scope", "user", MCPConfigInstaller.serverName]) == 0 {
            return
        }
        guard let existing = try? Data(contentsOf: claudeCodeConfigURL),
              MCPConfigInstaller.installedCommand(in: existing) != nil,
              let updated = try? MCPConfigInstaller.removing(from: existing) else { return }
        try? existing.write(to: claudeCodeConfigURL.deletingLastPathComponent().appendingPathComponent(".claude.json.parchment-backup"), options: .atomic)
        try? updated.write(to: claudeCodeConfigURL, options: .atomic)
    }

    /// Runs Claude Code's command line and waits up to 15 seconds. Returns its exit status, or -1.
    private func runCLI(_ executable: URL, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return -1 }
        let deadline = Date().addingTimeInterval(15)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            return -1
        }
        return process.terminationStatus
    }

    /// The JSON Parchment adds to Claude Desktop's config, for the Connect dialog.
    var desktopEntryPreview: String {
        let entry = MCPConfigInstaller.entry(helperPath: Self.helperPath, client: "claude-desktop", includeType: false)
        let json = (try? JSONSerialization.data(withJSONObject: ["mcpServers": ["parchment": entry]], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: json, as: UTF8.self)
    }

    /// Adds Parchment's tools to Claude Desktop's config, after saving a backup next to it.
    func connectDesktop() throws {
        let existing = try? Data(contentsOf: desktopConfigURL)
        let entry = MCPConfigInstaller.entry(helperPath: Self.helperPath, client: "claude-desktop", includeType: false)
        let updated = try MCPConfigInstaller.installing(entry, into: existing)
        try FileManager.default.createDirectory(at: desktopConfigURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let existing {
            try existing.write(to: desktopConfigURL.deletingLastPathComponent().appendingPathComponent("claude_desktop_config.json.parchment-backup"), options: .atomic)
        }
        try updated.write(to: desktopConfigURL, options: .atomic)
        refreshConnection()
    }

    func disconnectDesktop() throws {
        if let existing = try? Data(contentsOf: desktopConfigURL) {
            try existing.write(to: desktopConfigURL.deletingLastPathComponent().appendingPathComponent("claude_desktop_config.json.parchment-backup"), options: .atomic)
            try MCPConfigInstaller.removing(from: existing).write(to: desktopConfigURL, options: .atomic)
        }
        refreshConnection()
    }

    /// The JSON Parchment adds to Claude Code's settings, for showing before connecting.
    var hookPreview: String {
        let data = (try? HookInstaller.installing(into: nil, command: HookInstaller.command(scriptPath: scriptURL.path))) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    var settingsPath: String {
        (HookInstaller.settingsURL(home: home).path as NSString).abbreviatingWithTildeInPath
    }

    var memoryPath: String {
        (InstructionsInstaller.memoryURL(home: home).path as NSString).abbreviatingWithTildeInPath
    }

    /// Writes the hook script and adds it to `~/.claude/settings.json`, and adds the task-state
    /// instructions to `~/.claude/CLAUDE.md`, after saving a backup of each.
    func connect() throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: inboxURL, withIntermediateDirectories: true)
        try Data(HookInstaller.script.utf8).write(to: scriptURL, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let existing = try? Data(contentsOf: settingsURL)
        let updated = try HookInstaller.installing(into: existing, command: HookInstaller.command(scriptPath: scriptURL.path))
        try fileManager.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let existing {
            try existing.write(to: backupURL, options: .atomic)
        }
        try updated.write(to: settingsURL, options: .atomic)

        let memory = try? String(contentsOf: memoryURL, encoding: .utf8)
        if let memory {
            try Data(memory.utf8).write(to: memoryBackupURL, options: .atomic)
        }
        try Data(InstructionsInstaller.installing(into: memory).utf8).write(to: memoryURL, options: .atomic)
        try installClaudeCodeTools()
        refreshConnection()
    }

    /// Removes Parchment's hook from the settings and its block from `CLAUDE.md` (after saving a
    /// backup of each) and deletes the script.
    func disconnect() throws {
        if let existing = try? Data(contentsOf: settingsURL) {
            try existing.write(to: backupURL, options: .atomic)
            try HookInstaller.removing(from: existing).write(to: settingsURL, options: .atomic)
        }
        if let memory = try? String(contentsOf: memoryURL, encoding: .utf8), InstructionsInstaller.isInstalled(in: memory) {
            try Data(memory.utf8).write(to: memoryBackupURL, options: .atomic)
            try Data(InstructionsInstaller.removing(from: memory).utf8).write(to: memoryURL, options: .atomic)
        }
        try? FileManager.default.removeItem(at: scriptURL)
        removeClaudeCodeTools()
        try? FileManager.default.removeItem(at: WaitingComments.directory(home: home))
        refreshConnection()
    }

    private var memoryBackupURL: URL {
        memoryURL.deletingLastPathComponent().appendingPathComponent("CLAUDE.md.parchment-backup")
    }

    private var backupURL: URL {
        settingsURL.deletingLastPathComponent().appendingPathComponent("settings.json.parchment-backup")
    }
}
