import Foundation
import Testing
@testable import ParchmentAgent

@Suite("Connecting Claude to Parchment's tools")
struct ConnectTests {
    @Test func mcpEntryIsAddedAndRemovedWithoutTouchingOthers() throws {
        let existing = Data(#"{"mcpServers":{"github":{"command":"gh-mcp"}},"theme":"dark"}"#.utf8)
        let entry = MCPConfigInstaller.entry(helperPath: "/Applications/Parchment.app/Contents/MacOS/parchment-mcp", client: "claude-desktop", includeType: false)
        let installed = try MCPConfigInstaller.installing(entry, into: existing)
        #expect(MCPConfigInstaller.installedCommand(in: installed) == "/Applications/Parchment.app/Contents/MacOS/parchment-mcp")
        let object = try #require(try JSONSerialization.jsonObject(with: installed) as? [String: Any])
        #expect(object["theme"] as? String == "dark")
        #expect(((object["mcpServers"] as? [String: Any])?["github"]) != nil)
        let parchment = try #require((object["mcpServers"] as? [String: Any])?["parchment"] as? [String: Any])
        #expect(parchment["args"] as? [String] == ["--client", "claude-desktop"])
        #expect(parchment["type"] == nil)

        let removed = try MCPConfigInstaller.removing(from: installed)
        #expect(MCPConfigInstaller.installedCommand(in: removed) == nil)
        let after = try #require(try JSONSerialization.jsonObject(with: removed) as? [String: Any])
        #expect(((after["mcpServers"] as? [String: Any])?["github"]) != nil)
    }

    @Test func mcpEntryInAMissingOrEmptyConfig() throws {
        let entry = MCPConfigInstaller.entry(helperPath: "/x/parchment-mcp", client: "claude-code", includeType: true)
        let fresh = try MCPConfigInstaller.installing(entry, into: nil)
        #expect(MCPConfigInstaller.installedCommand(in: fresh) == "/x/parchment-mcp")
        #expect(MCPConfigInstaller.installedCommand(in: Data("  \n".utf8)) == nil)
        let removed = try MCPConfigInstaller.removing(from: fresh)
        let object = try #require(try JSONSerialization.jsonObject(with: removed) as? [String: Any])
        #expect(object["mcpServers"] == nil)
        #expect(throws: MCPConfigInstaller.Failure.unreadableConfig) {
            try MCPConfigInstaller.installing(entry, into: Data("not json".utf8))
        }
    }

    @Test func parchmentToolsCountAsEditingTheirDocument() {
        let event = AgentEvent.decode(Data(#"{"session_id":"s","hook_event_name":"PostToolUse","tool_name":"mcp__parchment__edit_document","tool_input":{"path":"/p/plan.md","edits":[]}}"#.utf8), date: Date())
        #expect(event?.filePath == "/p/plan.md")
        #expect(event?.editsFile == true)
        let phrase = ActivityText.phrase(toolName: "mcp__parchment__edit_document", input: event?.toolInput)
        #expect(phrase.present == "Editing plan.md")
        #expect(ActivityText.phrase(toolName: "mcp__parchment__list_comments", input: nil).present == "Reading your comments")
    }

    @Test func waitingNoteIsTheBlockDecision() throws {
        let data = try #require(WaitingComments.hookOutput(files: [(path: "/p/plan.md", count: 2)]))
        #expect(data.last == 0x0A)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["decision"] as? String == "block")
        #expect((object["reason"] as? String)?.contains("/p/plan.md (2)") == true)
        #expect(WaitingComments.hookOutput(files: []) == nil)
        #expect(WaitingComments.fileURL(sessionID: "../etc", home: URL(fileURLWithPath: "/h")) == nil)
        #expect(WaitingComments.fileURL(sessionID: "abc-123", home: URL(fileURLWithPath: "/h"))?.lastPathComponent == "abc-123.json")
    }

    @Test func hookScriptPrintsTheWaitingNoteOnStopOnce() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("parchment-hook-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let script = home.appendingPathComponent("hook.sh")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data(HookInstaller.script.utf8).write(to: script)
        let waiting = try #require(WaitingComments.fileURL(sessionID: "abc-123", home: home))
        try FileManager.default.createDirectory(at: waiting.deletingLastPathComponent(), withIntermediateDirectories: true)
        let note = try #require(WaitingComments.hookOutput(files: [(path: "/p/plan.md", count: 1)]))
        try note.write(to: waiting)

        func run(_ input: String) throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [script.path]
            process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
            let stdin = Pipe()
            let stdout = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            try process.run()
            stdin.fileHandleForWriting.write(Data(input.utf8))
            try stdin.fileHandleForWriting.close()
            process.waitUntilExit()
            return String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }

        let stop = try run(#"{"session_id":"abc-123","hook_event_name":"Stop","stop_hook_active":false}"#)
        #expect(stop == String(decoding: note, as: UTF8.self))
        let again = try run(#"{"session_id":"abc-123","hook_event_name":"Stop","stop_hook_active":true}"#)
        #expect(again.isEmpty)
        let other = try run(#"{"session_id":"other","hook_event_name":"Stop"}"#)
        #expect(other.isEmpty)
        let tool = try run(#"{"session_id":"abc-123","hook_event_name":"PostToolUse"}"#)
        #expect(tool.isEmpty)
    }
}
