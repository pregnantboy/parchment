import Foundation

/// Takes the user from a page to its conversation in Orca, with the `orca` command inside Orca.app.
public struct Orca: Sendable {
    public static let bundleIdentifier = "com.stablyai.orca"

    /// Where a conversation runs, as `page.py` found it.
    public struct Place: Equatable, Sendable {
        /// Orca's name for the terminal. It gives out new ones when it starts again.
        public var terminal: String?
        /// The pane the terminal is in, which stays the same.
        public var pane: String?
        public var worktree: String?
        /// The folder the conversation is about.
        public var folder: String?

        public init(terminal: String? = nil, pane: String? = nil, worktree: String? = nil, folder: String? = nil) {
            self.terminal = terminal
            self.pane = pane
            self.worktree = worktree
            self.folder = folder
        }
    }

    public enum Shown: Sendable {
        case terminal
        /// The terminal was closed, or the conversation is a chat, so Orca shows its worktree.
        case worktree
    }

    private let command: URL

    /// - Parameter app: Orca.app.
    public init(app: URL) {
        command = app.appendingPathComponent("Contents/Resources/bin/orca")
    }

    /// Asks Orca to show a place. Its window still has to be brought to the front.
    /// - Parameter isStarting: Orca was only just opened, so it gets time to find its terminals again.
    @concurrent
    public func show(_ place: Place, isStarting: Bool = false) async -> Shown? {
        let clock = ContinuousClock()
        var deadline = clock.now + (isStarting ? .seconds(25) : .seconds(4))
        var hasAnswered = false
        while true {
            switch await showTerminal(of: place) {
            case .shown: return .terminal
            case .gone where !isStarting: deadline = clock.now
            case .gone:
                // It is up, but may still be putting its windows back.
                if !hasAnswered { deadline = min(deadline, clock.now + .seconds(5)) }
                hasAnswered = true
            case .silent: break
            }
            guard clock.now < deadline, (try? await Task.sleep(for: .milliseconds(500))) != nil else { break }
        }
        return await showWorktree(of: place) ? .worktree : nil
    }

    // MARK: Asking

    private enum Answer { case shown, gone, silent }

    private func showTerminal(of place: Place) async -> Answer {
        guard place.terminal != nil || place.pane != nil else { return .gone }
        if let terminal = place.terminal, await switched(to: terminal) { return .shown }
        guard let list = await ask(["terminal", "list", "--limit", "1000"], in: place)?["terminals"] as? [[String: Any]] else { return .silent }
        // The same pane under a new name, unless its terminal is gone too.
        let handles = list.filter { row in
            guard let tab = row["tabId"] as? String, let leaf = row["leafId"] as? String else { return false }
            return place.pane == "\(tab):\(leaf)"
        }.compactMap { $0["handle"] as? String }
        for handle in handles where handle != place.terminal {
            if await switched(to: handle) { return .shown }
        }
        // Orca knows the terminal, so its window just hasn't taken the request yet.
        return handles.isEmpty ? .gone : .silent
    }

    private func switched(to terminal: String) async -> Bool {
        let answer = await ask(["terminal", "switch", "--terminal", terminal])
        return (answer?["focus"] as? [String: Any])?["navigated"] as? Bool == true
    }

    private func showWorktree(of place: Place) async -> Bool {
        if let worktree = place.worktree, await ask(["worktree", "activate", "--worktree", "id:" + worktree]) != nil { return true }
        // Orca finds the worktree a folder is in by itself.
        guard place.folder != nil else { return false }
        return await ask(["worktree", "activate", "--worktree", "active"], in: place) != nil
    }

    /// The `result` of one command, or nil when Orca said no or didn't answer.
    private func ask(_ arguments: [String], in place: Place? = nil) async -> [String: Any]? {
        // What comes from the notes is only ever a value, never an option.
        guard !zip(arguments, arguments.dropFirst()).contains(where: { $0 == "--terminal" && $1.hasPrefix("-") }) else { return nil }
        guard let output = await run(arguments + ["--json"], in: place?.folder),
              let answer = try? JSONSerialization.jsonObject(with: output) as? [String: Any],
              answer["ok"] as? Bool == true else { return nil }
        return answer["result"] as? [String: Any] ?? [:]
    }

    private func run(_ arguments: [String], in folder: String?) async -> Data? {
        let command = command
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), output = Pipe()
                process.executableURL = command
                process.arguments = arguments
                // Parchment itself may have been opened from a terminal in Orca, and doesn't speak for it.
                process.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ORCA_") }
                var isFolder: ObjCBool = false
                if let folder, FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue {
                    process.currentDirectoryURL = URL(fileURLWithPath: folder, isDirectory: true)
                }
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch { return done.resume(returning: nil) }
                let limit = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: limit)
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                limit.cancel()
                done.resume(returning: data)
            }
        }
    }
}
