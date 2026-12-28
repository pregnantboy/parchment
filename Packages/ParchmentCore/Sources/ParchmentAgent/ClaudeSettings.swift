import Foundation

/// Changes to Claude Code's own files: `~/.claude/settings.json` and `~/.claude/CLAUDE.md`.
///
/// Parchment adds nothing to either. This takes out what earlier versions added, and turns off
/// another copy of the plugin. Everything else in both files is kept.
enum ClaudeSettings {
    enum Failure: Error, Equatable {
        /// The settings file exists but is not a JSON object. It is left untouched.
        case unreadable
    }

    /// In the command of every hook an earlier Parchment added.
    static let hookMarker = "Parchment/claude-hook.sh"
    static let noteStart = "<!-- parchment:task-states:start -->"
    static let noteEnd = "<!-- parchment:task-states:end -->"

    // MARK: The old hook

    static func hasOldHook(_ data: Data?) -> Bool {
        guard let data, let settings = try? object(from: data),
              let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { groups in
            (groups as? [[String: Any]])?.contains { group in
                (group["hooks"] as? [[String: Any]])?.contains(where: isOldHook) ?? false
            } ?? false
        }
    }

    /// Without the old hook, and without the groups and events it leaves empty.
    private static func withoutOldHook(_ hooks: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else {
                result[event] = value
                continue
            }
            let kept: [[String: Any]] = groups.compactMap { group in
                guard let entries = group["hooks"] as? [[String: Any]] else { return group }
                let others = entries.filter { !isOldHook($0) }
                if others.count == entries.count { return group }
                if others.isEmpty { return nil }
                var copy = group
                copy["hooks"] = others
                return copy
            }
            if !kept.isEmpty { result[event] = kept }
        }
        return result
    }

    private static func isOldHook(_ entry: [String: Any]) -> Bool {
        (entry["command"] as? String)?.contains(hookMarker) ?? false
    }

    // MARK: Other copies of the plugin

    /// Ids of installed plugins that go by the same name, like `parchment@parchment-test`. While
    /// one is on, Claude Code loads it instead of Parchment's own.
    static func otherCopies(_ data: Data?) -> [String] {
        guard let data, let settings = try? object(from: data),
              let plugins = settings["enabledPlugins"] as? [String: Any] else { return [] }
        return plugins.filter { id, isOn in
            id.hasPrefix(ClaudePlugin.name + "@") && !id.hasSuffix("@skills-dir") && (isOn as? Bool) != false
        }.keys.sorted()
    }

    // MARK: Cleaning up

    /// The settings with the old hook out and other copies of the plugin off, or nil when there
    /// is nothing to change.
    static func cleaned(_ data: Data) throws -> Data? {
        var settings = try object(from: data)
        let others = otherCopies(data)
        guard hasOldHook(data) || !others.isEmpty else { return nil }
        if let hooks = settings["hooks"] as? [String: Any] {
            let remaining = withoutOldHook(hooks)
            settings["hooks"] = remaining.isEmpty ? nil : remaining
        }
        if var plugins = settings["enabledPlugins"] as? [String: Any] {
            for id in others { plugins[id] = false }
            settings["enabledPlugins"] = plugins
        }
        var result = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        result.append(0x0A)
        return result
    }

    /// `CLAUDE.md` without the note an earlier Parchment added, or nil when it has none.
    static func withoutOldNote(_ text: String) -> String? {
        guard let start = text.range(of: noteStart) else { return nil }
        let end = text.range(of: noteEnd, range: start.upperBound..<text.endIndex)?.upperBound ?? text.endIndex
        var before = String(text[..<start.lowerBound])
        var after = String(text[end...])
        if after.hasPrefix("\n") { after.removeFirst() }
        if after.isEmpty {
            while before.hasSuffix("\n\n") { before.removeLast() }
        }
        return before + after
    }

    private static func object(from data: Data) throws -> [String: Any] {
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
            return [:]
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.unreadable
        }
        return object
    }
}
