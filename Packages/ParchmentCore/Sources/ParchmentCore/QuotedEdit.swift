/// An edit that names its place by quoting the text there, the way Claude edits a document it read:
/// "replace `500 teams` with `750 teams`", "insert this after `## Risks\n`".
public struct QuotedEdit: Hashable, Sendable {
    public enum Action: Hashable, Sendable {
        case replace(with: String)
        case insertBefore(String)
        case insertAfter(String)
    }

    public var find: String
    /// Which occurrence to use, counting from 1. Required when the quote appears more than once.
    public var nth: Int?
    public var action: Action

    public init(find: String, nth: Int? = nil, action: Action) {
        self.find = find
        self.nth = nth
        self.action = action
    }

    public enum Failure: Error, Hashable, Sendable, CustomStringConvertible {
        case emptyQuote
        case notFound(quote: String)
        case ambiguous(quote: String, count: Int)
        case nthOutOfRange(quote: String, nth: Int, count: Int)

        /// Written for Claude: says what went wrong and what to do next.
        public var description: String {
            switch self {
            case .emptyQuote:
                "The text to find is empty. Quote a few words from the document."
            case let .notFound(quote):
                "\"\(quote)\" is not in the document. Read it again and quote the text as it stands now."
            case let .ambiguous(quote, count):
                "\"\(quote)\" appears \(count) times. Quote more words, or pass nth (1 to \(count))."
            case let .nthOutOfRange(quote, nth, count):
                "nth is \(nth) but \"\(quote)\" appears \(count) time\(count == 1 ? "" : "s")."
            }
        }
    }

    /// The change this edit makes to `text`, and the text it puts in.
    public func change(in text: MarkdownText) -> Result<(change: TextChange, inserted: String), Failure> {
        let needle = Array(find.utf16)
        guard !needle.isEmpty else { return .failure(.emptyQuote) }
        let found = text.occurrences(of: needle)
        let location: Int
        switch (found.count, nth) {
        case (0, _):
            return .failure(.notFound(quote: find))
        case let (count, nth?):
            guard nth >= 1, nth <= count else { return .failure(.nthOutOfRange(quote: find, nth: nth, count: count)) }
            location = found[nth - 1]
        case (1, nil):
            location = found[0]
        case let (count, nil):
            return .failure(.ambiguous(quote: find, count: count))
        }

        let replaced: MarkdownRange
        let inserted: String
        switch action {
        case let .replace(with):
            replaced = MarkdownRange(location: location, length: needle.count)
            inserted = with
        case let .insertBefore(new):
            replaced = MarkdownRange(location: location, length: 0)
            inserted = new
        case let .insertAfter(new):
            replaced = MarkdownRange(location: location + needle.count, length: 0)
            inserted = new
        }
        let change = TextChange(
            oldRange: replaced,
            newRange: MarkdownRange(location: replaced.location, length: inserted.utf16.count)
        )
        return .success((change, inserted))
    }

    /// Applies `edits` one after another, each finding its quote in the text the previous one left.
    /// Stops at the first failure and changes nothing.
    public static func apply(
        _ edits: [QuotedEdit],
        to text: MarkdownText
    ) -> Result<(text: MarkdownText, changes: [TextChange]), IndexedFailure> {
        var units = text.units
        var changes: [TextChange] = []
        for (index, edit) in edits.enumerated() {
            switch edit.change(in: MarkdownText(units: units)) {
            case let .failure(failure):
                return .failure(IndexedFailure(index: index, failure: failure))
            case let .success((change, inserted)):
                units.replaceSubrange(change.oldRange.range, with: Array(inserted.utf16))
                changes.append(change)
            }
        }
        return .success((MarkdownText(units: units), changes))
    }

    /// Which edit in a list failed, and why.
    public struct IndexedFailure: Error, Hashable, Sendable, CustomStringConvertible {
        public var index: Int
        public var failure: Failure

        public var description: String { "Edit \(index + 1): \(failure)" }
    }
}
