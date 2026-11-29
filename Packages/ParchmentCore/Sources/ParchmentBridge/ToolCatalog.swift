import ParchmentAgent

/// A tool Parchment offers Claude over MCP.
public struct ToolSpec: Sendable, Equatable {
    public var name: String
    public var description: String
    /// JSON Schema for the arguments.
    public var inputSchema: JSONValue
    /// True for tools that only read.
    public var readOnly: Bool
}

/// Every tool, in one place for the helper (which lists them) and the app (which runs them).
public enum ToolCatalog {
    public static let listDocuments = "list_documents"
    public static let openDocument = "open_document"
    public static let readDocument = "read_document"
    public static let editDocument = "edit_document"
    public static let addPlaceholder = "add_placeholder"
    public static let fillPlaceholder = "fill_placeholder"
    public static let listComments = "list_comments"
    public static let replyToComment = "reply_to_comment"
    public static let addComment = "add_comment"
    public static let suggestEdit = "suggest_edit"

    /// Shown to Claude as the server's instructions.
    public static let instructions = """
    Parchment is the Markdown editor the user reads and edits documents in. For a Markdown file that is \
    open in Parchment, use these tools instead of writing the file directly: your edits type in live while \
    the user keeps editing, nothing they type is lost, and you can see and answer their comments. \
    read_document shows the window's current text, including edits the user has not saved yet. \
    After each change you make, call list_comments with waiting_only to see whether the user asked you something.
    """

    public static let all: [ToolSpec] = [
        ToolSpec(
            name: listDocuments,
            description: "List the documents open in Parchment, with their paths and how many comments wait for you.",
            inputSchema: schema([:], required: []),
            readOnly: true
        ),
        ToolSpec(
            name: openDocument,
            description: "Open a Markdown file in Parchment (in the background) so the user can watch and you can use the other tools on it. Creates the file when it does not exist and create is true.",
            inputSchema: schema([
                "path": string("Absolute path of the .md file."),
                "create": boolean("Create an empty file first when it does not exist.")
            ], required: ["path"]),
            readOnly: false
        ),
        ToolSpec(
            name: readDocument,
            description: "Read a document as it is in the Parchment window right now, unsaved edits included. Optionally lists its comments, suggestions and placeholders.",
            inputSchema: schema([
                "path": string("Absolute path of the document."),
                "with_annotations": boolean("Also list comments, suggestions and placeholders.")
            ], required: ["path"]),
            readOnly: true
        ),
        ToolSpec(
            name: editDocument,
            description: """
            Edit a document in place. Each edit quotes existing text exactly (find) and either replaces it or inserts \
            new text before or after it. Edits apply in order, each to the text the previous one left. If the quote \
            appears more than once, quote more words or pass nth (1 = first). The new text types in live in the \
            user's window; the user may be typing elsewhere at the same time, which is fine.
            """,
            inputSchema: schema([
                "path": string("Absolute path of the document."),
                "edits": .object([
                    "type": .string("array"),
                    "minItems": .number(1),
                    "items": schema([
                        "find": string("Exact text in the document, a few words or more."),
                        "nth": integer("Which occurrence of find, counting from 1, when it appears more than once."),
                        "replace_with": string("Text to put in place of find."),
                        "insert_before": string("Text to insert right before find."),
                        "insert_after": string("Text to insert right after find.")
                    ], required: ["find"])
                ])
            ], required: ["path", "edits"]),
            readOnly: false
        ),
        ToolSpec(
            name: addPlaceholder,
            description: """
            Show the user where you will write next before you write it: adds a blank line after the line holding \
            `after` (or at the end) with a faded note of what is coming, like "Risks: what could slip". Returns its \
            id; fill it with fill_placeholder.
            """,
            inputSchema: schema([
                "path": string("Absolute path of the document."),
                "intent": string("What will go here, in a few words."),
                "after": string("Quote of the text the placeholder goes after, usually a heading. Omit for the end of the document."),
                "nth": integer("Which occurrence of after, counting from 1.")
            ], required: ["path", "intent"]),
            readOnly: false
        ),
        ToolSpec(
            name: fillPlaceholder,
            description: "Replace a placeholder with its Markdown. The text types in live.",
            inputSchema: schema([
                "path": string("Absolute path of the document."),
                "id": string("The placeholder's id from add_placeholder."),
                "markdown": string("The Markdown to write there.")
            ], required: ["path", "id", "markdown"]),
            readOnly: false
        ),
        ToolSpec(
            name: listComments,
            description: "List comment threads on a document: the words each is on, who said what, and whether it waits for you (the user asked you to act on it and has not had an answer).",
            inputSchema: schema([
                "path": string("Absolute path of the document."),
                "waiting_only": boolean("Only threads waiting for you."),
                "include_resolved": boolean("Include resolved threads.")
            ], required: ["path"]),
            readOnly: true
        ),
        ToolSpec(
            name: replyToComment,
            description: "Reply in a comment thread, usually after making the change it asked for. Say what you changed, briefly. Pass resolve to close the thread when it is done.",
            inputSchema: schema([
                "path": string("Absolute path of the document."),
                "thread_id": string("The thread's id from list_comments."),
                "body": string("Your reply."),
                "resolve": boolean("Mark the thread resolved.")
            ], required: ["path", "thread_id", "body"]),
            readOnly: false
        ),
        ToolSpec(
            name: addComment,
            description: "Leave a comment on some words for the user, such as a question or a note, without changing the text.",
            inputSchema: schema([
                "path": string("Absolute path of the document."),
                "quote": string("Exact words the comment is about."),
                "nth": integer("Which occurrence of quote, counting from 1."),
                "body": string("The comment.")
            ], required: ["path", "quote", "body"]),
            readOnly: false
        ),
        ToolSpec(
            name: suggestEdit,
            description: "Propose a change the user accepts or rejects, instead of making it. Use when the user asked for suggestions, or the change is a judgement call on their words.",
            inputSchema: schema([
                "path": string("Absolute path of the document."),
                "find": string("Exact text to replace."),
                "nth": integer("Which occurrence of find, counting from 1."),
                "replace_with": string("The proposed text (empty to propose deleting)."),
                "note": string("A short reason, shown on the card.")
            ], required: ["path", "find", "replace_with"]),
            readOnly: false
        )
    ]

    public static func spec(named name: String) -> ToolSpec? {
        all.first { $0.name == name }
    }

    private static func schema(_ properties: [String: JSONValue], required: [String]) -> JSONValue {
        .object([
            "type": .string("object"),
            "properties": .object(properties),
            "required": .array(required.map(JSONValue.string)),
            "additionalProperties": .bool(false)
        ])
    }

    private static func string(_ description: String) -> JSONValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func boolean(_ description: String) -> JSONValue {
        .object(["type": .string("boolean"), "description": .string(description)])
    }

    private static func integer(_ description: String) -> JSONValue {
        .object(["type": .string("integer"), "minimum": .number(1), "description": .string(description)])
    }
}
