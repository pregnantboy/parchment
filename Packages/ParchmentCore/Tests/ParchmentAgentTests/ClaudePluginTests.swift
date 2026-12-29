import Foundation
import Testing
import ParchmentCore
@testable import ParchmentAgent

/// `ClaudePlugin/parchment`, as the app bundles it.
private let bundled = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("ClaudePlugin/parchment", isDirectory: true)

private func withHome(_ body: (URL) throws -> Void) throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    try body(home.resolvingSymlinksInPath())
}

private func json(_ url: URL) throws -> NSDictionary {
    try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary)
}

@Suite("Connecting to Claude Code")
struct ClaudePluginTests {
    @Test func connectingCopiesTheWholePlugin() throws {
        try withHome { home in
            let plugin = ClaudePlugin(source: bundled, home: home)
            #expect(!plugin.isInstalled)
            try plugin.install()
            #expect(plugin.isInstalled)
            #expect(!plugin.needsUpdate)
            for file in [".claude-plugin/plugin.json", "hooks/hooks.json", "scripts/page.py", "skills/start/SKILL.md"] {
                #expect(try Data(contentsOf: plugin.folder.appendingPathComponent(file)) == Data(contentsOf: bundled.appendingPathComponent(file)))
            }
            // Nothing else was there, so nothing else was made.
            #expect(try FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent(".claude").path) == ["skills"])
        }
    }

    @Test func connectingTakesOutTheOldHookAndTurnsOffOtherCopies() throws {
        try withHome { home in
            let settings = home.appendingPathComponent(".claude/settings.json")
            let memory = home.appendingPathComponent(".claude/CLAUDE.md")
            let before = Data("""
            {"model": "opus", "enabledPlugins": {"parchment@parchment-test": true, "parchment-x@y": true},
             "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "'/x/Parchment/claude-hook.sh'"}]},
                                {"hooks": [{"type": "command", "command": "mine.sh"}]}],
                       "SessionEnd": [{"hooks": [{"type": "command", "command": "'/x/Parchment/claude-hook.sh'"}]}]}}
            """.utf8)
            try before.write(to: settings)
            try Data("Mine first.\n\n\(ClaudeSettings.noteStart)\nx\n\(ClaudeSettings.noteEnd)\n".utf8).write(to: memory)

            let plugin = ClaudePlugin(source: bundled, home: home)
            #expect(plugin.hasOldHook)
            #expect(plugin.otherCopies == ["parchment@parchment-test"])
            try plugin.install()
            #expect(!plugin.hasOldHook)
            #expect(plugin.otherCopies.isEmpty)
            #expect(try json(settings) == [
                "model": "opus",
                "enabledPlugins": ["parchment@parchment-test": false, "parchment-x@y": true],
                "hooks": ["Stop": [["hooks": [["type": "command", "command": "mine.sh"]]]]]
            ])
            #expect(try String(contentsOf: memory, encoding: .utf8) == "Mine first.\n")
            #expect(try Data(contentsOf: home.appendingPathComponent(".claude/settings.json.parchment-backup")) == before)
        }
    }

    @Test func brokenSettingsStopItBeforeAnythingChanges() throws {
        try withHome { home in
            let settings = home.appendingPathComponent(".claude/settings.json")
            try Data("{ nope".utf8).write(to: settings)
            let plugin = ClaudePlugin(source: bundled, home: home)
            #expect(throws: ClaudePlugin.Failure.unreadableSettings) { try plugin.install() }
            #expect(!plugin.isInstalled)
            #expect(try String(contentsOf: settings, encoding: .utf8) == "{ nope")
        }
    }

    @Test func someoneElsesFolderIsLeftAlone() throws {
        try withHome { home in
            let plugin = ClaudePlugin(source: bundled, home: home)
            try FileManager.default.createDirectory(at: plugin.folder, withIntermediateDirectories: true)
            try Data("mine".utf8).write(to: plugin.folder.appendingPathComponent("SKILL.md"))
            #expect(throws: ClaudePlugin.Failure.folderTaken) { try plugin.install() }
            try plugin.remove()
            #expect(FileManager.default.fileExists(atPath: plugin.folder.appendingPathComponent("SKILL.md").path))
        }
    }

    @Test func onlyANewerPluginReplacesTheInstalledOne() throws {
        try withHome { home in
            let plugin = ClaudePlugin(source: bundled, home: home)
            try plugin.install()
            let manifest = plugin.folder.appendingPathComponent(".claude-plugin/plugin.json")
            let extra = plugin.folder.appendingPathComponent("old.txt")
            try Data("x".utf8).write(to: extra)
            try Data(#"{"name": "parchment", "version": "0.9.12"}"#.utf8).write(to: manifest)
            #expect(plugin.needsUpdate)
            try plugin.update()
            #expect(!plugin.needsUpdate)
            #expect(!FileManager.default.fileExists(atPath: extra.path))
            try Data(#"{"name": "parchment", "version": "99.0"}"#.utf8).write(to: manifest)
            #expect(!plugin.needsUpdate)
        }
    }

    @Test func disconnectingLeavesPagesAndComments() throws {
        try withHome { home in
            let page = home.appendingPathComponent("Parchment/pantry/lists.md")
            try FileManager.default.createDirectory(at: page.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("# Lists\n".utf8).write(to: page)
            let plugin = ClaudePlugin(source: bundled, home: home)
            try plugin.install()
            let mailbox = Mailbox(folder: Mailbox.folder(home: home), pages: home.appendingPathComponent("Parchment"))
            try mailbox.approve(page, as: "# Lists\n")
            let comments = CommentStore.file(home: home)
            try Data("{}".utf8).write(to: comments)

            try plugin.remove()
            #expect(!plugin.isInstalled)
            #expect(!FileManager.default.fileExists(atPath: Mailbox.folder(home: home).path))
            #expect(FileManager.default.fileExists(atPath: page.path))
            #expect(FileManager.default.fileExists(atPath: comments.path))
        }
    }
}

/// The app's half and the plugin's half, talking to each other through real files.
@Suite("Comments and approvals", .enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/python3")))
struct MailboxTests {
    private static let text = "# Lists\n\n> Why.\n\n## Steps\n- [ ] Add a table\n- [ ] Save taps\n"

    /// Runs a hook the way Claude Code does, and returns what it printed.
    private func hook(_ what: String, _ event: String, home: URL, _ more: [String: Any] = [:], environment: [String: String] = [:]) throws -> String {
        try run(what, event, home: home, more, environment: environment).output
    }

    private func run(_ what: String, _ event: String, home: URL, _ more: [String: Any] = [:], environment: [String: String] = [:]) throws -> (output: String, errors: String, status: Int32) {
        var input: [String: Any] = ["session_id": "s1", "cwd": home.path, "hook_event_name": event]
        input.merge(more) { $1 }
        let process = Process(), stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [bundled.appendingPathComponent("scripts/page.py").path, what]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"].merging(environment) { $1 }
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        stdin.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: input))
        try stdin.fileHandleForWriting.close()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        let errors = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(decoding: output, as: UTF8.self), String(decoding: errors, as: UTF8.self), process.terminationStatus)
    }

    private func started(_ body: (URL, URL, Mailbox) throws -> Void) throws {
        try withHome { home in
            let said = try hook("start", "UserPromptExpansion", home: home, ["command_args": "lists"])
            #expect(said.contains("Parchment page for this conversation"))
            let project = try #require(try FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent("Parchment").path).first)
            let page = home.appendingPathComponent("Parchment/\(project)/lists.md")
            try Data(Self.text.utf8).write(to: page)
            try body(home, page, Mailbox(folder: Mailbox.folder(home: home), pages: home.appendingPathComponent("Parchment")))
        }
    }

    @Test func aConversationShowsUntilItEnds() throws {
        try started { home, page, mailbox in
            #expect(mailbox.conversation(on: page)?.state == .working)
            _ = try hook("halted", "Interrupt", home: home)
            #expect(mailbox.conversation(on: page)?.state == .stopped)
            #expect(mailbox.conversation(on: page.deletingLastPathComponent().appendingPathComponent("other.md")) == nil)
            _ = try hook("ended", "SessionEnd", home: home)
            #expect(mailbox.conversation(on: page) == nil)
        }
    }

    @Test func aQuestionInTheTerminalShowsUntilClaudeGoesOn() throws {
        try started { home, page, mailbox in
            _ = try hook("prompted", "PermissionRequest", home: home, ["tool_name": "Bash"])
            #expect(mailbox.conversation(on: page)?.state == .permission)
            _ = try hook("batch", "PostToolBatch", home: home)
            #expect(mailbox.conversation(on: page)?.state == .working)
            // A helper's question counts too, and is over when the helper goes on.
            _ = try hook("prompted", "PermissionRequest", home: home, ["tool_name": "Bash", "agent_id": "a1"])
            #expect(mailbox.conversation(on: page)?.state == .permission)
            _ = try hook("batch", "PostToolBatch", home: home, ["agent_id": "a1"])
            #expect(mailbox.conversation(on: page)?.state == .working)
            // The plan's own question is gate()'s.
            let question = ["questions": [["question": "Build this plan?"]]]
            _ = try hook("prompted", "PermissionRequest", home: home, ["tool_name": "AskUserQuestion", "tool_input": question])
            #expect(mailbox.conversation(on: page)?.state == .working)
        }
    }

    @Test func aConversationInOrcaSaysWhereItIs() throws {
        try started { home, page, mailbox in
            #expect(mailbox.allConversations().place(of: page) == nil)
            let orca = ["ORCA_TERMINAL_HANDLE": "term_1", "ORCA_PANE_KEY": "tab:leaf", "ORCA_WORKTREE_ID": "repo::/w"]
            _ = try hook("batch", "PostToolBatch", home: home, environment: orca)
            let place = Orca.Place(terminal: "term_1", pane: "tab:leaf", worktree: "repo::/w", folder: home.path)
            #expect(mailbox.allConversations().place(of: page) == place)
            // The page shows the newest conversation that is still open, so it leads to that one.
            let file = Mailbox.folder(home: home).appendingPathComponent("sessions/other.json")
            let real = try #require(realpath(page.path, nil).map { String(cString: $0) })
            func other(_ state: String) throws {
                let more: [String: Any] = ["page": real, "state": state, "pid": Int(getpid()), "at": Date().timeIntervalSince1970 + 5, "orca": ["terminal": "term_2"]]
                try JSONSerialization.data(withJSONObject: more).write(to: file)
            }
            try other("working")
            #expect(mailbox.allConversations().place(of: page)?.terminal == "term_2")
            try other("ended")
            #expect(mailbox.allConversations().place(of: page) == place)
            try FileManager.default.removeItem(at: file)
            // Its terminal may still be open once Claude has gone.
            _ = try hook("ended", "SessionEnd", home: home, environment: orca)
            #expect(mailbox.conversation(on: page) == nil)
            #expect(mailbox.allConversations().place(of: page) == place)
            // A chat has only its folder. Resumed in another terminal app, it isn't in Orca any more.
            _ = try hook("session", "SessionStart", home: home, environment: ["ORCA_AGENT_SESSION_ID": "c1"])
            #expect(mailbox.allConversations().place(of: page) == Orca.Place(folder: home.path))
            _ = try hook("batch", "PostToolBatch", home: home)
            #expect(mailbox.allConversations().place(of: page) == nil)
        }
    }

    @Test func aWorkingClaudeThatFallsSilentStopsCounting() throws {
        try started { home, page, mailbox in
            let later = Date().addingTimeInterval(Mailbox.longestSilence + 60)
            #expect(mailbox.conversation(on: page, now: later)?.state == .quiet)
            // One that waits for the user may take its time.
            _ = try hook("stop", "Stop", home: home, ["stop_hook_active": true])
            #expect(mailbox.conversation(on: page, now: later)?.state == .idle)
        }
    }

    #if canImport(Darwin)
    @Test func aProgramThatTookOverTheNumberIsNotClaude() throws {
        try started { home, page, mailbox in
            let folder = Mailbox.folder(home: home).appendingPathComponent("sessions")
            let file = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first { $0.pathExtension == "json" })
            var saved = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            // Long before this test's own process, whose number it has, started.
            saved["at"] = Date().timeIntervalSince1970 - 86_400
            try JSONSerialization.data(withJSONObject: saved).write(to: file)
            #expect(mailbox.conversation(on: page) == nil)
        }
    }
    #endif

    @Test func aCommentReachesClaudeOnceAndItsReplyComesBack() throws {
        try started { home, page, mailbox in
            let read = FeaturePage(Self.text)
            let comment = try #require(PlanComment("Why?", on: .step(1), of: read))
            try mailbox.send(comment, on: read, at: page)
            #expect(mailbox.statuses(on: page) == [comment.id: .sent])
            let said = try hook("batch", "PostToolBatch", home: home)
            #expect(said.contains(#"Step 2, \"Save taps\": Why?"#))
            #expect(mailbox.statuses(on: page) == [comment.id: .received(reply: nil)])
            #expect(try hook("batch", "PostToolBatch", home: home).isEmpty)
            mailbox.forget(comment.id, on: page)
            #expect(mailbox.statuses(on: page).isEmpty)
        }
    }

    @Test func aCommentWakesAnIdleClaudeAndGetsItsAnswer() throws {
        try started { home, page, mailbox in
            let read = FeaturePage(Self.text)
            _ = try hook("used", "PostToolUse", home: home, ["tool_name": "Edit", "tool_input": ["file_path": page.path]])
            _ = try hook("stop", "Stop", home: home)
            #expect(mailbox.conversation(on: page)?.state == .idle)
            let first = try #require(PlanComment("Why?", on: .step(1), of: read))
            let second = try #require(PlanComment("Simpler", on: .step(0), of: read))
            try mailbox.send(first, on: read, at: page, now: Date(timeIntervalSince1970: 1))
            try mailbox.send(second, on: read, at: page, now: Date(timeIntervalSince1970: 2))

            let woken = try run("listen", "Stop", home: home)
            #expect(woken.status == 2)
            #expect(woken.errors.contains("Why?"))
            #expect(!woken.errors.contains("Simpler"))
            _ = try hook("stop", "Stop", home: home, ["last_assistant_message": "So nothing gets lost."])
            #expect(mailbox.statuses(on: page) == [first.id: .received(reply: "So nothing gets lost."), second.id: .sent])
        }
    }

    @Test func anApprovalNeverWakesClaudeAsAnApproval() throws {
        try started { home, page, mailbox in
            _ = try hook("used", "PostToolUse", home: home, ["tool_name": "Edit", "tool_input": ["file_path": page.path]])
            _ = try hook("stop", "Stop", home: home)
            try mailbox.approve(page, as: Self.text)
            let woken = try run("listen", "Stop", home: home)
            #expect(woken.status == 2)
            #expect(woken.errors.contains("Ask for approval now"))
            #expect(!woken.errors.contains("approved"))
            #expect(mailbox.isApproving(page))
        }
    }

    @Test func anApprovalOfAnOlderPageDoesNotCount() throws {
        try started { home, page, mailbox in
            try mailbox.approve(page, as: "# Lists as it was\n")
            let read = FeaturePage(Self.text)
            let question = ["questions": [["question": "Build this plan?", "header": "Plan"]]]
            // The comment sent later is what answers. The old approval is gone.
            Task.detached {
                try await Task.sleep(for: .milliseconds(1500))
                try mailbox.send(#require(PlanComment("Drop it", on: .step(1), of: read)), on: read, at: page)
            }
            let said = try hook("gate", "PermissionRequest", home: home, ["tool_name": "AskUserQuestion", "tool_input": question])
            #expect(said.contains("Not yet. My comment: Step 2"))
            #expect(!said.contains("Build it"))
            #expect(!mailbox.isApproving(page))
        }
    }

    @Test func aPlanFromPlanModeGoesOnThePageAndKeepsTheRest() throws {
        try started { home, page, mailbox in
            try Data("# Lists\n\n> Why.\n\n## Steps\n- [x] Old\n\n## Decisions\n- Where? **On the phone** (you)\n".utf8).write(to: page)
            let plan = "# Lists\n\n> Why now.\n\n## Approach\nHow?\n\n## Steps\n- [x] Old\n- [ ] New\n"
            let expected = "# Lists\n\n> Why now.\n\n## Approach\nHow?\n\n## Steps\n- [x] Old\n- [ ] New\n\n## Decisions\n- Where? **On the phone** (you)\n"
            try mailbox.approve(page, as: expected)
            let said = try hook("gate", "PermissionRequest", home: home, ["tool_name": "ExitPlanMode", "tool_input": ["plan": plan], "permission_mode": "plan"])
            #expect(try String(contentsOf: page, encoding: .utf8) == expected)
            #expect(said.contains(#""behavior": "allow""#))
        }
    }

    @Test func otherConversationsAreLeftAlone() throws {
        try started { home, page, mailbox in
            try mailbox.approve(page, as: Self.text)
            for (what, event) in [("batch", "PostToolBatch"), ("stop", "Stop"), ("asked", "UserPromptSubmit"), ("session", "SessionStart"), ("allow", "PreToolUse")] {
                #expect(try hook(what, event, home: home, ["session_id": "another", "tool_input": ["file_path": page.path]]).isEmpty)
            }
            let question = ["questions": [["question": "Build this plan?"]]]
            #expect(try hook("gate", "PermissionRequest", home: home, ["session_id": "another", "tool_name": "AskUserQuestion", "tool_input": question]).isEmpty)
            #expect(mailbox.isApproving(page))
        }
    }

    @Test func approvingAnswersClaudesQuestion() throws {
        try started { home, page, mailbox in
            #expect(!mailbox.isApproving(page))
            try mailbox.approve(page, as: Self.text)
            #expect(mailbox.isApproving(page))
            let question = ["questions": [["question": "Build this plan?", "header": "Plan"]]]
            let said = try hook("gate", "PermissionRequest", home: home, ["tool_name": "AskUserQuestion", "tool_input": question])
            #expect(said.contains(#""answers": {"Build this plan?": "Build it"}"#))
            #expect(!mailbox.isApproving(page))
        }
    }
}
