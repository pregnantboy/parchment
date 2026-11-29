import AppKit
import ParchmentAgent
import ParchmentBridge
import ParchmentCore

/// Runs Claude's tool calls against the open document windows.
enum ToolHandlers {
    static func handle(_ request: BridgeRequest) async -> BridgeResponse {
        let author: AnnotationAuthor = request.client == .claudeDesktop ? .claudeDesktop : .claudeCode
        do {
            let text = try await run(request.tool, arguments: request.arguments, author: author)
            return BridgeResponse(id: request.id, text: text)
        } catch let failure as ToolFailure {
            return BridgeResponse(id: request.id, text: failure.message, isError: true)
        } catch {
            return BridgeResponse(id: request.id, text: "That didn\u{2019}t work: \(error.localizedDescription)", isError: true)
        }
    }

    private static func run(_ tool: String, arguments: [String: JSONValue], author: AnnotationAuthor) async throws -> String {
        let registry = DocumentRegistry.shared
        switch tool {
        case ToolCatalog.listDocuments:
            let lines = registry.controllers.compactMap { controller -> String? in
                guard let url = controller.fileURL else { return nil }
                let waiting = controller.annotations.annotations.threadsWaitingForClaude.count
                return "- \(url.path)" + (waiting > 0 ? " (\(waiting) comment\(waiting == 1 ? "" : "s") waiting for you)" : "")
            }
            return lines.isEmpty ? "No documents are open in Parchment." : lines.joined(separator: "\n")

        case ToolCatalog.openDocument:
            let url = try fileURL(arguments)
            if !FileManager.default.fileExists(atPath: url.path) {
                guard arguments["create"]?.bool == true else {
                    throw ToolFailure("\(url.path) does not exist. Pass create: true to make it.")
                }
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data().write(to: url)
            }
            let controller = try await registry.openController(for: url)
            let lineCount = controller.currentText.units.reduce(0) { $1 == 10 ? $0 + 1 : $0 } + 1
            return "Opened \(url.path) in Parchment (\(lineCount) lines)."

        case ToolCatalog.readDocument:
            let controller = try await controller(arguments)
            var output = controller.textView?.string ?? ""
            if arguments["with_annotations"]?.bool == true {
                output += "\n\n" + describeAnnotations(of: controller, waitingOnly: false, includeResolved: false)
            }
            return output

        case ToolCatalog.editDocument:
            let controller = try await controller(arguments)
            let edits = try parseEdits(arguments["edits"])
            return try controller.applyClaudeEdits(edits, author: author)

        case ToolCatalog.addPlaceholder:
            let controller = try await controller(arguments)
            let intent = try requiredString(arguments, "intent")
            return try controller.addClaudePlaceholder(
                intent: intent,
                after: arguments["after"]?.string,
                nth: arguments["nth"]?.int,
                author: author
            )

        case ToolCatalog.fillPlaceholder:
            let controller = try await controller(arguments)
            return try controller.fillClaudePlaceholder(
                id: try requiredString(arguments, "id"),
                markdown: try requiredString(arguments, "markdown"),
                author: author
            )

        case ToolCatalog.listComments:
            let controller = try await controller(arguments)
            return describeAnnotations(
                of: controller,
                waitingOnly: arguments["waiting_only"]?.bool == true,
                includeResolved: arguments["include_resolved"]?.bool == true,
                commentsOnly: true
            )

        case ToolCatalog.replyToComment:
            let controller = try await controller(arguments)
            let threadID = try requiredString(arguments, "thread_id")
            guard controller.annotations.annotations.threads.contains(where: { $0.id == threadID }) else {
                throw ToolFailure("No comment thread \(threadID). Call list_comments for the current ids.")
            }
            controller.annotations.reply(
                to: threadID,
                body: try requiredString(arguments, "body"),
                author: author,
                resolve: arguments["resolve"]?.bool == true
            )
            controller.noteClaudeActivity(author)
            return arguments["resolve"]?.bool == true ? "Replied and resolved." : "Replied."

        case ToolCatalog.addComment:
            let controller = try await controller(arguments)
            let range = try controller.find(try requiredString(arguments, "quote"), nth: arguments["nth"]?.int)
            let id = controller.annotations.addThread(
                range: range,
                in: controller.currentText,
                body: try requiredString(arguments, "body"),
                author: author,
                toClaude: false
            )
            controller.showComments()
            controller.noteClaudeActivity(author)
            return "Comment added (thread \(id))."

        case ToolCatalog.suggestEdit:
            let controller = try await controller(arguments)
            let range = try controller.find(try requiredString(arguments, "find"), nth: arguments["nth"]?.int)
            let id = controller.annotations.addSuggestion(
                range: range,
                in: controller.currentText,
                replacement: arguments["replace_with"]?.string ?? "",
                author: author,
                origin: .mcp,
                note: arguments["note"]?.string
            )
            controller.showComments()
            controller.noteClaudeActivity(author)
            return "Suggestion \(id) is waiting for the user to accept or reject it."

        default:
            throw ToolFailure("Parchment has no tool named \(tool).")
        }
    }

    // MARK: Arguments

    private static func fileURL(_ arguments: [String: JSONValue]) throws -> URL {
        let path = try requiredString(arguments, "path")
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { throw ToolFailure("path must be absolute, like /Users/you/notes/plan.md.") }
        return URL(fileURLWithPath: expanded).standardizedFileURL
    }

    private static func controller(_ arguments: [String: JSONValue]) async throws -> EditorController {
        let url = try fileURL(arguments)
        guard FileManager.default.fileExists(atPath: url.path) || DocumentRegistry.shared.controller(for: url) != nil else {
            throw ToolFailure("\(url.path) does not exist. Use open_document with create: true to start it.")
        }
        return try await DocumentRegistry.shared.openController(for: url)
    }

    private static func requiredString(_ arguments: [String: JSONValue], _ key: String) throws -> String {
        guard let value = arguments[key]?.string else { throw ToolFailure("\(key) is required.") }
        return value
    }

    private static func parseEdits(_ value: JSONValue?) throws -> [QuotedEdit] {
        guard let items = value?.array, !items.isEmpty else { throw ToolFailure("edits must be a list with at least one edit.") }
        return try items.enumerated().map { index, item in
            guard let find = item["find"]?.string else { throw ToolFailure("Edit \(index + 1) has no find.") }
            let nth = item["nth"]?.int
            let actions: [QuotedEdit.Action] = [
                item["replace_with"]?.string.map { QuotedEdit.Action.replace(with: $0) },
                item["insert_before"]?.string.map { QuotedEdit.Action.insertBefore($0) },
                item["insert_after"]?.string.map { QuotedEdit.Action.insertAfter($0) }
            ].compactMap { $0 }
            guard actions.count == 1 else {
                throw ToolFailure("Edit \(index + 1) needs exactly one of replace_with, insert_before or insert_after.")
            }
            return QuotedEdit(find: find, nth: nth, action: actions[0])
        }
    }

    // MARK: Describing annotations

    private static func describeAnnotations(
        of controller: EditorController,
        waitingOnly: Bool,
        includeResolved: Bool,
        commentsOnly: Bool = false
    ) -> String {
        let store = controller.annotations
        let annotations = store.annotations
        let text = controller.currentText
        func lineNumber(_ id: String) -> String {
            guard let range = store.range(of: id), range.location <= text.length else { return "detached: its words are gone" }
            let line = text.units[0..<range.location].reduce(1) { $1 == 10 ? $0 + 1 : $0 }
            return "line \(line)"
        }
        var sections: [String] = []

        let threads = annotations.threads.filter { thread in
            if waitingOnly { return thread.isWaitingForClaude }
            return includeResolved || !thread.isResolved
        }
        if threads.isEmpty {
            sections.append(waitingOnly ? "No comments are waiting for you." : "No comments.")
        } else {
            var lines = ["Comments:"]
            for thread in threads {
                var flags = [lineNumber(thread.id)]
                if thread.isWaitingForClaude { flags.append("waiting for you") }
                if thread.isResolved { flags.append("resolved") }
                lines.append("[thread \(thread.id)] on \"\(thread.anchor.quote)\" (\(flags.joined(separator: ", ")))")
                for comment in thread.comments {
                    let who = comment.author == .person ? "User" : "Claude"
                    lines.append("  \(who): \(comment.body)")
                }
            }
            sections.append(lines.joined(separator: "\n"))
        }

        if !commentsOnly {
            if !annotations.suggestions.isEmpty {
                var lines = ["Suggestions waiting for the user:"]
                for suggestion in annotations.suggestions {
                    let who = suggestion.author == .person ? "user" : "Claude"
                    lines.append("[suggestion \(suggestion.id)] by \(who), \(lineNumber(suggestion.id)): replace \"\(suggestion.anchor.quote)\" with \"\(suggestion.replacement)\"")
                }
                sections.append(lines.joined(separator: "\n"))
            }
            if !annotations.placeholders.isEmpty {
                var lines = ["Placeholders:"]
                for placeholder in annotations.placeholders {
                    lines.append("[placeholder \(placeholder.id)] \(lineNumber(placeholder.id)): \(placeholder.intent)")
                }
                sections.append(lines.joined(separator: "\n"))
            }
        }
        return sections.joined(separator: "\n\n")
    }
}
