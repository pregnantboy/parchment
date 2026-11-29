/// Points at a piece of text by quoting it, so a comment or suggestion finds its words again after the
/// file was edited somewhere else (another editor, git, Claude rewriting the file).
///
/// Like the W3C Web Annotation TextQuoteSelector: the exact quote plus a little text before and after it,
/// and the offset where it was, used only to choose between equal quotes. An empty quote marks a
/// position between two characters (a placeholder) and is found by its context alone.
public struct TextAnchor: Codable, Hashable, Sendable {
    public var quote: String
    public var prefix: String
    public var suffix: String
    /// UTF-16 offset of the quote when the anchor was made.
    public var offsetHint: Int

    /// How many UTF-16 units of context are kept on each side.
    public static let contextLength = 32

    public init(quote: String, prefix: String = "", suffix: String = "", offsetHint: Int = 0) {
        self.quote = quote
        self.prefix = prefix
        self.suffix = suffix
        self.offsetHint = offsetHint
    }

    /// An anchor for `range` of `text`. Context never splits a surrogate pair.
    public init(range: MarkdownRange, in text: MarkdownText) {
        let units = text.units
        let start = min(max(range.location, 0), units.count)
        let end = min(max(range.upperBound, start), units.count)
        var prefixStart = max(0, start - Self.contextLength)
        if prefixStart > 0, prefixStart < units.count, Self.isLowSurrogate(units[prefixStart]) {
            prefixStart += 1
        }
        var suffixEnd = min(units.count, end + Self.contextLength)
        if suffixEnd < units.count, suffixEnd > 0, Self.isHighSurrogate(units[suffixEnd - 1]) {
            suffixEnd -= 1
        }
        self.init(
            quote: String(decoding: units[start..<end], as: UTF16.self),
            prefix: String(decoding: units[prefixStart..<start], as: UTF16.self),
            suffix: String(decoding: units[end..<suffixEnd], as: UTF16.self),
            offsetHint: start
        )
    }

    /// Where the quote is in `text` now, or `nil` when it is gone (the anchor is detached).
    ///
    /// When the quote appears more than once, the place whose surrounding text matches the saved
    /// context best wins; ties go to the place closest to `offsetHint`.
    public func resolve(in text: MarkdownText) -> MarkdownRange? {
        let quoteUnits = Array(quote.utf16)
        let prefixUnits = Array(prefix.utf16)
        let suffixUnits = Array(suffix.utf16)

        if quoteUnits.isEmpty {
            return resolvePosition(in: text, prefix: prefixUnits, suffix: suffixUnits)
        }

        var best: (score: Int, distance: Int, location: Int)?
        for location in text.occurrences(of: quoteUnits) {
            let before = commonSuffixLength(prefixUnits, text.units, endingAt: location)
            let after = commonPrefixLength(suffixUnits, text.units, startingAt: location + quoteUnits.count)
            let score = before + after
            let distance = abs(location - offsetHint)
            if let current = best, (current.score, -current.distance) >= (score, -distance) { continue }
            best = (score, distance, location)
        }
        return best.map { MarkdownRange(location: $0.location, length: quoteUnits.count) }
    }

    private func resolvePosition(in text: MarkdownText, prefix: [UInt16], suffix: [UInt16]) -> MarkdownRange? {
        let candidates: [Int]
        if prefix.isEmpty, suffix.isEmpty {
            candidates = [min(max(offsetHint, 0), text.length)]
        } else if !prefix.isEmpty, !suffix.isEmpty, case let both = text.occurrences(of: prefix + suffix), !both.isEmpty {
            candidates = both.map { $0 + prefix.count }
        } else {
            // Context changed on one side: fall back to whichever side is still there.
            let afterPrefix = prefix.isEmpty ? [] : text.occurrences(of: prefix).map { $0 + prefix.count }
            let beforeSuffix = suffix.isEmpty ? [] : text.occurrences(of: suffix)
            candidates = afterPrefix + beforeSuffix
        }
        guard let location = candidates.min(by: { abs($0 - offsetHint) < abs($1 - offsetHint) }) else { return nil }
        return MarkdownRange(location: location, length: 0)
    }

    private func commonSuffixLength(_ context: [UInt16], _ units: [UInt16], endingAt end: Int) -> Int {
        var count = 0
        while count < context.count, end - count - 1 >= 0,
              context[context.count - 1 - count] == units[end - count - 1] {
            count += 1
        }
        return count
    }

    private func commonPrefixLength(_ context: [UInt16], _ units: [UInt16], startingAt start: Int) -> Int {
        var count = 0
        while count < context.count, start + count < units.count, context[count] == units[start + count] {
            count += 1
        }
        return count
    }

    private static func isHighSurrogate(_ unit: UInt16) -> Bool { unit >= 0xD800 && unit <= 0xDBFF }
    private static func isLowSurrogate(_ unit: UInt16) -> Bool { unit >= 0xDC00 && unit <= 0xDFFF }
}

extension MarkdownText {
    /// Every offset where `needle` starts, overlapping matches included. Empty needles match nowhere.
    func occurrences(of needle: [UInt16]) -> [Int] {
        guard let first = needle.first, needle.count <= units.count else { return [] }
        var found: [Int] = []
        var location = 0
        let last = units.count - needle.count
        while location <= last {
            if units[location] == first {
                var index = 1
                while index < needle.count, units[location + index] == needle[index] {
                    index += 1
                }
                if index == needle.count {
                    found.append(location)
                }
            }
            location += 1
        }
        return found
    }
}
