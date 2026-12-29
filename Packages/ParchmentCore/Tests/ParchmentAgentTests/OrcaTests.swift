import Foundation
import Testing
@testable import ParchmentAgent

/// Against a stand-in for the `orca` command that knows some terminals and worktrees, and writes
/// down what it was asked.
@Suite("Opening a conversation in Orca")
struct OrcaTests {
    private func withOrca(terminals: [String: String] = [:], worktree: String? = nil, _ body: (Orca, () -> [String]) async throws -> Void) async throws {
        let app = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/Orca.app", isDirectory: true)
        let bin = app.appendingPathComponent("Contents/Resources/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        let rows = terminals.map { handle, pane in
            let parts = pane.split(separator: ":")
            return #"{"handle":"\#(handle)","tabId":"\#(parts[0])","leafId":"\#(parts[1])"}"#
        }.joined(separator: ",")
        let script = """
        #!/bin/sh
        echo "$*" >> "\(app.path)/asked"
        no() { echo '{"ok":false,"error":{"code":"terminal_handle_stale"}}'; exit 1; }
        case "$1 $2" in
          "terminal switch") case " \(terminals.keys.joined(separator: " ")) " in *" $4 "*) echo '{"ok":true,"result":{"focus":{"navigated":true}}}';; *) no;; esac;;
          "terminal list") echo '{"ok":true,"result":{"terminals":[\(rows)]}}';;
          "worktree activate") [ "$4" = "\(worktree ?? "none")" ] && echo '{"ok":true,"result":{}}' || no;;
        esac
        """
        let command = bin.appendingPathComponent("orca")
        try Data(script.utf8).write(to: command)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: command.path)
        try await body(Orca(app: app)) {
            ((try? String(contentsOf: app.appendingPathComponent("asked"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
    }

    @Test func itShowsTheTerminal() async throws {
        try await withOrca(terminals: ["term_1": "t:a"]) { orca, asked in
            #expect(await orca.show(Orca.Place(terminal: "term_1", pane: "t:a")) == .terminal)
            #expect(asked() == ["terminal switch --terminal term_1 --json"])
        }
    }

    @Test func aTerminalWithANewNameIsFoundByItsPane() async throws {
        try await withOrca(terminals: ["term_9": "t:a", "term_8": "t:b"]) { orca, asked in
            #expect(await orca.show(Orca.Place(terminal: "term_1", pane: "t:a", worktree: "w")) == .terminal)
            #expect(asked().last == "terminal switch --terminal term_9 --json")
        }
    }

    @Test func aClosedTerminalOpensItsWorktree() async throws {
        try await withOrca(terminals: ["term_8": "t:b"], worktree: "id:w") { orca, _ in
            #expect(await orca.show(Orca.Place(terminal: "term_1", pane: "t:a", worktree: "w")) == .worktree)
        }
        try await withOrca(worktree: "active") { orca, _ in
            #expect(await orca.show(Orca.Place(folder: "/tmp")) == .worktree)
        }
    }

    @Test func nothingLeftIsSaid() async throws {
        try await withOrca { orca, _ in
            #expect(await orca.show(Orca.Place(terminal: "term_1", pane: "t:a", worktree: "w", folder: "/tmp")) == nil)
        }
        #expect(await Orca(app: URL(fileURLWithPath: "/nowhere/Orca.app")).show(Orca.Place(folder: "/tmp")) == nil)
    }

    @Test func aTerminalNameIsNeverAnOption() async throws {
        try await withOrca { orca, asked in
            _ = await orca.show(Orca.Place(terminal: "--help"))
            #expect(!asked().contains { $0.contains("--help") })
        }
    }
}
