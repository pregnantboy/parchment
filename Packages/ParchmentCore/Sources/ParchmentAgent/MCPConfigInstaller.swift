import Foundation

/// Adds Parchment's MCP server to a client's JSON config and removes it: Claude Desktop's
/// `claude_desktop_config.json`, or Claude Code's `~/.claude.json` when its command line isn't found.
///
/// Both keep servers under `mcpServers`, by name. Only the `parchment` entry is touched.
public enum MCPConfigInstaller {
    public static let serverName = "parchment"

    public enum Failure: Error, Equatable {
        /// The config file exists but is not a JSON object. It is left untouched.
        case unreadableConfig
    }

    public static func claudeDesktopConfigURL(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
    }

    public static func claudeCodeConfigURL(home: URL) -> URL {
        home.appendingPathComponent(".claude.json")
    }

    /// Where Claude Code's command line is usually installed. GUI apps don't get the shell's PATH.
    public static func claudeCLICandidates(home: URL) -> [URL] {
        [
            home.appendingPathComponent(".local/bin/claude"),
            home.appendingPathComponent(".claude/local/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
            URL(fileURLWithPath: "/usr/local/bin/claude")
        ]
    }

    /// The server entry: the helper's path and which client it serves.
    public static func entry(helperPath: String, client: String, includeType: Bool) -> [String: Any] {
        var entry: [String: Any] = ["command": helperPath, "args": ["--client", client]]
        if includeType { entry["type"] = "stdio" }
        return entry
    }

    /// The helper path of the installed entry, or `nil` when there is none.
    public static func installedCommand(in data: Data?) -> String? {
        guard let data, let config = try? object(from: data),
              let servers = config["mcpServers"] as? [String: Any],
              let server = servers[serverName] as? [String: Any] else { return nil }
        return server["command"] as? String
    }

    public static func installing(_ entry: [String: Any], into data: Data?) throws -> Data {
        var config = try data.map(object(from:)) ?? [:]
        var servers = config["mcpServers"] as? [String: Any] ?? [:]
        servers[serverName] = entry
        config["mcpServers"] = servers
        return try serialize(config)
    }

    public static func removing(from data: Data) throws -> Data {
        var config = try object(from: data)
        guard var servers = config["mcpServers"] as? [String: Any] else { return try serialize(config) }
        servers[serverName] = nil
        config["mcpServers"] = servers.isEmpty ? nil : servers
        return try serialize(config)
    }

    private static func object(from data: Data) throws -> [String: Any] {
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
            return [:]
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.unreadableConfig
        }
        return object
    }

    private static func serialize(_ config: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        return data
    }
}

/// What the Stop hook tells Claude Code when comments wait for it, so it answers them before stopping.
public enum WaitingComments {
    public static func directory(home: URL) -> URL {
        HookInstaller.supportDirectory(home: home).appendingPathComponent("Waiting", isDirectory: true)
    }

    /// The file the hook prints for a session. Session ids are UUIDs; anything else is refused.
    public static func fileURL(sessionID: String, home: URL) -> URL? {
        guard !sessionID.isEmpty, sessionID.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return directory(home: home).appendingPathComponent(sessionID + ".json")
    }

    /// The hook's output: `{"decision":"block","reason":…}` on one line.
    public static func hookOutput(files: [(path: String, count: Int)]) -> Data? {
        guard !files.isEmpty else { return nil }
        let list = files.map { "\($0.path) (\($0.count))" }.joined(separator: ", ")
        let reason = "The user left comments for you in Parchment that are waiting for an answer: \(list). "
            + "Call Parchment's list_comments tool with waiting_only, make the changes they ask for, "
            + "and reply to each thread with reply_to_comment before you finish."
        let object: [String: Any] = ["decision": "block", "reason": reason]
        guard var data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        data.append(0x0A)
        return data
    }
}
