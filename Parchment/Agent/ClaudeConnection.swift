import AppKit
import Observation
import ParchmentAgent

/// Connecting Parchment to Claude Code, which puts Parchment's plugin where Claude Code finds it.
@Observable
final class ClaudeConnection {
    static let shared = ClaudeConnection()

    private(set) var isConnected = false
    /// Whether an earlier Parchment's hook is still there. Connecting takes it out, and so does disconnecting.
    private(set) var hasOldHook = false

    @ObservationIgnored private let plugin: ClaudePlugin?

    private init() {
        plugin = Bundle.main.url(forResource: "ClaudePlugin", withExtension: nil).map {
            ClaudePlugin(source: $0.appendingPathComponent(ClaudePlugin.name), home: FileManager.default.homeDirectoryForCurrentUser)
        }
    }

    /// A newer Parchment brings its newer plugin along. It's Parchment's own folder, so it doesn't ask.
    func start() {
        if let plugin, plugin.needsUpdate { try? plugin.update() }
        refresh()
    }

    /// Looks again, since the plugin can be removed from Claude Code's side too.
    func refresh() {
        let isInstalled = plugin?.isInstalled ?? false
        if isConnected != isInstalled { isConnected = isInstalled }
        let hasHook = plugin?.hasOldHook ?? false
        if hasOldHook != hasHook { hasOldHook = hasHook }
    }

    // MARK: The dialogs. Each says what changes before changing it.

    func confirmConnect() {
        guard let plugin else { return }
        guard Self.hasPython else {
            return show("Parchment needs Apple\u{2019}s command line tools.", "Run xcode-select --install in Terminal, then connect again.")
        }
        var changes = ["Adds the plugin to ~/.claude/skills/parchment: one skill, /parchment:start, and the hooks that carry your comments and approvals."]
        if plugin.hasOldHook {
            changes.append("Takes out the hook and note an earlier Parchment added.")
        }
        if !plugin.otherCopies.isEmpty {
            changes.append("Turns off \(plugin.otherCopies.joined(separator: ", ")), which it replaces.")
        }
        let details = changes.map { "\u{2022} " + $0 }.joined(separator: "\n") + "\n\nIt does nothing in a conversation until you run /parchment:start there."
        guard ask("Connect Parchment to Claude Code?", details, action: "Connect") else { return }
        change("connect to") { try plugin.install() }
        if isConnected {
            show("Connected", "Conversations that are already open need /reload-plugins first.\n\nThen run /parchment:start in one.")
        }
    }

    func confirmDisconnect() {
        guard let plugin else { return }
        guard ask("Disconnect Parchment from Claude Code?", "This removes everything Parchment added to Claude Code. Your pages and comments stay.", action: "Disconnect") else { return }
        change("disconnect from") { try plugin.remove() }
    }

    private func change(_ verb: String, _ body: () throws -> Void) {
        do {
            try body()
        } catch ClaudePlugin.Failure.unreadableSettings {
            show("Parchment couldn\u{2019}t \(verb) Claude Code.", "~/.claude/settings.json isn\u{2019}t valid JSON, so Parchment left it alone. Fix the file and try again.")
        } catch ClaudePlugin.Failure.folderTaken {
            show("Parchment couldn\u{2019}t \(verb) Claude Code.", "There is already something else in ~/.claude/skills/parchment. Move it away and try again.")
        } catch {
            show("Parchment couldn\u{2019}t \(verb) Claude Code.", error.localizedDescription)
        }
        refresh()
    }

    private func ask(_ title: String, _ text: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func show(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    /// The hooks run on the Python in Apple's command line tools. Without those, calling it puts
    /// up an install dialog instead.
    private static var hasPython: Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
