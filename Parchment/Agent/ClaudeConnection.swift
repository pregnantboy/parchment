import AppKit
import Observation
import ParchmentAgent

/// The hook an earlier Parchment added to Claude Code, to show Claude's work in the editor.
///
/// The editor is gone and nothing reads those events yet, so all that's left here is to take the
/// hook out again, and to keep what it sends from piling up until then.
@Observable
final class ClaudeConnection {
    static let shared = ClaudeConnection()

    /// Whether Parchment's hook is in Claude Code's settings.
    private(set) var isConnected = false

    @ObservationIgnored private let home = FileManager.default.homeDirectoryForCurrentUser
    @ObservationIgnored private var emptyingTask: Task<Void, Never>?

    /// Resolved, so a file that is a symlink into a dotfiles folder stays a symlink.
    private var settingsURL: URL { HookInstaller.settingsURL(home: home).resolvingSymlinksInPath() }
    private var memoryURL: URL { InstructionsInstaller.memoryURL(home: home).resolvingSymlinksInPath() }

    private init() {}

    func start() {
        guard emptyingTask == nil else { return }
        refresh()
        // The hook writes a file per event for as long as Parchment runs.
        let inbox = EventInbox(directory: HookInstaller.inboxURL(home: home))
        emptyingTask = Task {
            while !Task.isCancelled {
                _ = inbox.drain()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func refresh() {
        isConnected = HookInstaller.isInstalled(in: try? Data(contentsOf: settingsURL))
    }

    // MARK: Disconnecting

    func confirmDisconnect() {
        let alert = NSAlert()
        alert.messageText = "Disconnect Parchment from Claude Code?"
        alert.informativeText = """
        An earlier Parchment added a hook to ~/.claude/settings.json and a note to ~/.claude/CLAUDE.md. \
        Plans works without them. Parchment removes only those two, and saves a backup next to each file.
        """
        alert.addButton(withTitle: "Disconnect")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try disconnect()
        } catch {
            showError(error)
        }
    }

    /// Removes Parchment's hook from the settings and its block from `CLAUDE.md` (after saving a
    /// backup of each) and deletes the script.
    private func disconnect() throws {
        if let settings = try? Data(contentsOf: settingsURL) {
            let updated = try HookInstaller.removing(from: settings)
            try settings.write(to: backup(of: settingsURL), options: .atomic)
            try updated.write(to: settingsURL, options: .atomic)
        }
        if let memory = try? String(contentsOf: memoryURL, encoding: .utf8), InstructionsInstaller.isInstalled(in: memory) {
            try Data(memory.utf8).write(to: backup(of: memoryURL), options: .atomic)
            try Data(InstructionsInstaller.removing(from: memory).utf8).write(to: memoryURL, options: .atomic)
        }
        try? FileManager.default.removeItem(at: HookInstaller.scriptURL(home: home))
        refresh()
    }

    private func backup(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".parchment-backup")
    }

    private func showError(_ error: any Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Parchment couldn\u{2019}t disconnect from Claude Code."
        if let failure = error as? HookInstaller.Failure, failure == .unreadableSettings {
            alert.informativeText = "~/.claude/settings.json isn\u{2019}t valid JSON, so Parchment left it alone. Fix the file and try again."
        } else {
            alert.informativeText = error.localizedDescription
        }
        alert.runModal()
    }
}
