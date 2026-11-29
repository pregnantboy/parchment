/// Keeps the live ranges of anchored comments and suggestions in step with edits, so they do not have
/// to be searched for again after every keystroke.
///
/// Anchors are resolved once when the document opens (or reloads), then each `TextChange` shifts them.
/// An anchor whose whole text is deleted or replaced becomes detached: it is kept and listed, not dropped.
public struct AnchorTracker<ID: Hashable & Sendable>: Sendable {
    public private(set) var ranges: [ID: MarkdownRange] = [:]
    public private(set) var detached: Set<ID> = []

    public init() {}

    /// Finds every anchor in `text`, replacing what was tracked before.
    public mutating func resolve(_ anchors: [ID: TextAnchor], in text: MarkdownText) {
        ranges = [:]
        detached = []
        for (id, anchor) in anchors {
            if let range = anchor.resolve(in: text) {
                ranges[id] = range
            } else {
                detached.insert(id)
            }
        }
    }

    /// Starts tracking `range` for `id` (a comment the person just made, say).
    public mutating func track(_ id: ID, range: MarkdownRange) {
        ranges[id] = range
        detached.remove(id)
    }

    public mutating func remove(_ id: ID) {
        ranges[id] = nil
        detached.remove(id)
    }

    /// Moves every range through `change`.
    ///
    /// Text inserted right before a range pushes it along; text inserted right after it stays outside.
    /// A change inside a range grows or shrinks it. A change that removes the start or the end trims the
    /// range to the words that survive.
    public mutating func apply(_ change: TextChange) {
        let start = change.oldRange.location
        let end = change.oldRange.upperBound
        let inserted = change.newRange.length
        let delta = inserted - change.oldRange.length

        for (id, range) in ranges {
            if end <= range.location {
                // Before the range (an insertion exactly at its start counts as before).
                ranges[id] = MarkdownRange(location: range.location + delta, length: range.length)
            } else if start >= range.upperBound {
                continue
            } else if !range.isEmpty, start <= range.location, end >= range.upperBound {
                ranges[id] = nil
                detached.insert(id)
            } else {
                let newStart = range.location < start ? range.location : start + inserted
                let newEnd = range.upperBound > end ? range.upperBound + delta : start
                if range.isEmpty {
                    // A position inside replaced text lands after the replacement.
                    ranges[id] = MarkdownRange(location: start + inserted, length: 0)
                } else if newEnd > newStart {
                    ranges[id] = MarkdownRange(location: newStart, length: newEnd - newStart)
                } else {
                    ranges[id] = nil
                    detached.insert(id)
                }
            }
        }
    }

    /// A fresh anchor for `id` from its current range, for saving.
    public func anchor(for id: ID, in text: MarkdownText) -> TextAnchor? {
        ranges[id].map { TextAnchor(range: $0, in: text) }
    }
}
