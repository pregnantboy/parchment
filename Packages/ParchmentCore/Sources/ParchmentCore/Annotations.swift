/// Everything Parchment keeps about a document outside its Markdown: comment threads, suggestions and
/// placeholders. Stored as JSON in a hidden sidecar file next to the document (see `sidecarName`), so
/// the `.md` stays plain and portable.
///
/// Dates are seconds since 1970 and ids are strings, which keeps this package free of Foundation.
public struct DocumentAnnotations: Codable, Equatable, Sendable {
    /// The format this build writes. Files from a newer Parchment are refused rather than half read.
    public static let currentVersion = 1

    public var version: Int
    /// Links the sidecar to this document's history snapshots, and finds a sidecar again after a rename.
    public var documentID: String
    public var threads: [CommentThread]
    public var suggestions: [Suggestion]
    public var placeholders: [Placeholder]

    public init(
        documentID: String,
        threads: [CommentThread] = [],
        suggestions: [Suggestion] = [],
        placeholders: [Placeholder] = []
    ) {
        self.version = Self.currentVersion
        self.documentID = documentID
        self.threads = threads
        self.suggestions = suggestions
        self.placeholders = placeholders
    }

    public var isEmpty: Bool { threads.isEmpty && suggestions.isEmpty && placeholders.isEmpty }

    /// Threads sent to Claude whose last word is the person's.
    public var threadsWaitingForClaude: [CommentThread] { threads.filter(\.isWaitingForClaude) }

    /// The hidden sidecar's file name for a document file name: `plan.md` → `.plan.md.parchment`.
    public static func sidecarName(forFileName name: String) -> String {
        ".\(name).parchment"
    }

    /// The document file name a sidecar belongs to, or `nil` when `name` is not a sidecar name.
    public static func documentName(forSidecarName name: String) -> String? {
        let suffix = ".parchment"
        guard name.hasPrefix("."), name.hasSuffix(suffix), name.count > 1 + suffix.count else { return nil }
        return String(name.dropFirst().dropLast(suffix.count))
    }

    public enum DecodingFailure: Error, Equatable, Sendable {
        /// Written by a newer Parchment; leave the file alone.
        case newerVersion(Int)
    }

    private enum CodingKeys: String, CodingKey {
        case version, documentID, threads, suggestions, placeholders
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard version <= Self.currentVersion else { throw DecodingFailure.newerVersion(version) }
        self.version = version
        documentID = try container.decode(String.self, forKey: .documentID)
        threads = try container.decodeIfPresent([CommentThread].self, forKey: .threads) ?? []
        suggestions = try container.decodeIfPresent([Suggestion].self, forKey: .suggestions) ?? []
        placeholders = try container.decodeIfPresent([Placeholder].self, forKey: .placeholders) ?? []
    }
}

/// Who wrote a comment or suggestion.
public enum AnnotationAuthor: String, Codable, Hashable, Sendable {
    case person
    case claudeCode
    case claudeDesktop

    public var isClaude: Bool { self != .person }
}

public struct Comment: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var author: AnnotationAuthor
    public var body: String
    /// Seconds since 1970.
    public var createdAt: Double

    public init(id: String, author: AnnotationAuthor, body: String, createdAt: Double) {
        self.id = id
        self.author = author
        self.body = body
        self.createdAt = createdAt
    }
}

/// A comment on some words and the replies under it.
public struct CommentThread: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var anchor: TextAnchor
    public var comments: [Comment]
    /// The person sent this thread to Claude: Claude should act on it and reply.
    public var toClaude: Bool
    public var isResolved: Bool

    public init(id: String, anchor: TextAnchor, comments: [Comment], toClaude: Bool = false, isResolved: Bool = false) {
        self.id = id
        self.anchor = anchor
        self.comments = comments
        self.toClaude = toClaude
        self.isResolved = isResolved
    }

    /// Sent to Claude, open, and the person spoke last.
    public var isWaitingForClaude: Bool {
        toClaude && !isResolved && comments.last?.author == .person
    }
}

/// A proposed replacement for some words, shown as a card to accept or reject.
public struct Suggestion: Codable, Hashable, Sendable, Identifiable {
    public enum Origin: String, Codable, Hashable, Sendable {
        /// Claude proposed it through Parchment's MCP tools.
        case mcp
        /// Claude changed the file on disk where the person was also editing; this is Claude's version.
        case mergeConflict
        /// The person typed it in Suggesting mode.
        case person
    }

    public var id: String
    /// The words to replace. An empty quote means an insertion at that position.
    public var anchor: TextAnchor
    public var replacement: String
    public var author: AnnotationAuthor
    public var origin: Origin
    public var note: String?
    /// Seconds since 1970.
    public var createdAt: Double

    public init(
        id: String,
        anchor: TextAnchor,
        replacement: String,
        author: AnnotationAuthor,
        origin: Origin,
        note: String? = nil,
        createdAt: Double
    ) {
        self.id = id
        self.anchor = anchor
        self.replacement = replacement
        self.author = author
        self.origin = origin
        self.note = note
        self.createdAt = createdAt
    }
}

/// Where Claude will write next, drawn as a faded line with what is coming ("Risks: what could slip").
public struct Placeholder: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    /// A position (empty quote) found by its context.
    public var anchor: TextAnchor
    public var intent: String
    public var author: AnnotationAuthor

    public init(id: String, anchor: TextAnchor, intent: String, author: AnnotationAuthor) {
        self.id = id
        self.anchor = anchor
        self.intent = intent
        self.author = author
    }
}
