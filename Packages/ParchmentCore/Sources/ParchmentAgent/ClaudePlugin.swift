import Foundation

/// Parchment's plugin for Claude Code: a skill that starts a page, and hooks that keep the page
/// current and bring in comments and approvals.
///
/// Claude Code loads any plugin folder in `~/.claude/skills` when a conversation starts, so
/// connecting is copying the folder there, and disconnecting is deleting it.
public struct ClaudePlugin: Sendable {
    public static let name = "parchment"

    public enum Failure: Error, Equatable {
        /// `~/.claude/settings.json` isn't valid JSON, so nothing was changed.
        case unreadableSettings
        /// Something else is in `~/.claude/skills/parchment`.
        case folderTaken
    }

    /// The plugin inside the app.
    private let source: URL
    private let home: URL

    public init(source: URL, home: URL) {
        self.source = source
        self.home = home
    }

    /// What Parchment keeps for itself, apart from the user's pages.
    public static func supportFolder(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/Parchment", isDirectory: true)
    }

    public var folder: URL { home.appendingPathComponent(".claude/skills/\(Self.name)", isDirectory: true) }
    private var support: URL { Self.supportFolder(home: home) }
    /// Resolved, so a file that is a symlink into a dotfiles folder stays a symlink.
    private var settings: URL { home.appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath() }
    private var memory: URL { home.appendingPathComponent(".claude/CLAUDE.md").resolvingSymlinksInPath() }

    // MARK: State

    public var isInstalled: Bool { installedVersion != nil }
    public var installedVersion: String? { Self.version(of: folder) }
    /// True when the app brings a newer plugin than the one installed. An older app never
    /// replaces a newer plugin.
    public var needsUpdate: Bool {
        guard let installed = installedVersion, let bundled = Self.version(of: source) else { return false }
        return bundled.compare(installed, options: .numeric) == .orderedDescending
    }

    /// Whether an earlier Parchment's hook is still in Claude Code's settings.
    public var hasOldHook: Bool { ClaudeSettings.hasOldHook(try? Data(contentsOf: settings)) }
    /// Other plugins of the same name that connecting turns off.
    public var otherCopies: [String] { ClaudeSettings.otherCopies(try? Data(contentsOf: settings)) }

    private static func version(of plugin: URL) -> String? {
        struct Manifest: Decodable {
            var name: String
            var version: String
        }
        guard let data = try? Data(contentsOf: plugin.appendingPathComponent(".claude-plugin/plugin.json")),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data), manifest.name == name else { return nil }
        return manifest.version
    }

    // MARK: Changes

    /// Puts the plugin in place, and takes out what would run beside it.
    public func install() throws {
        let files = FileManager.default
        guard isInstalled || !files.fileExists(atPath: folder.path) else { throw Failure.folderTaken }
        try cleanUp()
        try update()
    }

    /// Replaces the installed plugin with the app's, all at once, so Claude Code never sees half of it.
    public func update() throws {
        let files = FileManager.default
        let skills = folder.deletingLastPathComponent()
        try files.createDirectory(at: skills, withIntermediateDirectories: true)
        // Not under skills, where Claude Code would load it.
        try files.createDirectory(at: support, withIntermediateDirectories: true)
        let fresh = support.appendingPathComponent("plugin-\(UUID().uuidString)", isDirectory: true)
        defer { try? files.removeItem(at: fresh) }
        try Self.copy(source, to: fresh)
        if files.fileExists(atPath: folder.path) {
            try files.removeItem(at: folder)
        }
        try files.moveItem(at: fresh, to: folder)
    }

    /// Takes out everything Parchment added to Claude Code. The user's pages and comments stay.
    public func remove() throws {
        try cleanUp()
        if isInstalled { try FileManager.default.removeItem(at: folder) }
        try? FileManager.default.removeItem(at: Mailbox.folder(home: home))
    }

    /// Takes out what earlier versions added, after saving a backup of each file.
    private func cleanUp() throws {
        if let data = try? Data(contentsOf: settings) {
            do {
                if let cleaned = try ClaudeSettings.cleaned(data) {
                    try data.write(to: Self.backup(of: settings), options: .atomic)
                    try cleaned.write(to: settings, options: .atomic)
                }
            } catch ClaudeSettings.Failure.unreadable {
                throw Failure.unreadableSettings
            }
        }
        if let text = try? String(contentsOf: memory, encoding: .utf8), let cleaned = ClaudeSettings.withoutOldNote(text) {
            try Data(text.utf8).write(to: Self.backup(of: memory), options: .atomic)
            try Data(cleaned.utf8).write(to: memory, options: .atomic)
        }
        try? FileManager.default.removeItem(at: support.appendingPathComponent("claude-hook.sh"))
        try? FileManager.default.removeItem(at: support.appendingPathComponent("Inbox"))
    }

    private static func backup(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".parchment-backup")
    }

    /// File by file, so nothing that macOS noted about the downloaded app comes along.
    private static func copy(_ source: URL, to target: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: target, withIntermediateDirectories: true)
        for name in try files.contentsOfDirectory(atPath: source.path) where name != ".DS_Store" {
            let from = source.appendingPathComponent(name)
            let to = target.appendingPathComponent(name)
            var isFolder: ObjCBool = false
            _ = files.fileExists(atPath: from.path, isDirectory: &isFolder)
            if isFolder.boolValue {
                try copy(from, to: to)
            } else {
                try Data(contentsOf: from).write(to: to)
            }
        }
    }
}
