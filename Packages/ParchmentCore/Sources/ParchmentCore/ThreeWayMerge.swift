/// Merges two edited copies of a document that started from the same text, line by line.
///
/// Used when Claude changes a file on disk while the window has edits of its own: `base` is the text
/// the window and the disk last agreed on, `ours` is the window and `theirs` is the new disk text.
/// Lines only one side changed are taken from that side. Where both changed the same lines
/// differently, the merged text keeps ours and the conflict lists theirs, so nothing is lost.
public enum ThreeWayMerge {
    public struct Conflict: Hashable, Sendable {
        public var base: String
        public var ours: String
        public var theirs: String
        /// Where `ours` sits in the merged text.
        public var range: MarkdownRange

        public init(base: String, ours: String, theirs: String, range: MarkdownRange) {
            self.base = base
            self.ours = ours
            self.theirs = theirs
            self.range = range
        }
    }

    public struct Result: Equatable, Sendable {
        public var text: MarkdownText
        public var conflicts: [Conflict]

        public var isClean: Bool { conflicts.isEmpty }
    }

    public static func merge(base: MarkdownText, ours: MarkdownText, theirs: MarkdownText) -> Result {
        if ours == theirs || theirs == base { return Result(text: ours, conflicts: []) }
        if ours == base { return Result(text: theirs, conflicts: []) }

        var ids: [ArraySlice<UInt16>: Int] = [:]
        let baseLines = Lines(base, ids: &ids)
        let ourLines = Lines(ours, ids: &ids)
        let theirLines = Lines(theirs, ids: &ids)

        let ourHunks = SequenceDiff.hunks(baseLines.ids, ourLines.ids).map { Change(hunk: $0, side: .ours) }
        let theirHunks = SequenceDiff.hunks(baseLines.ids, theirLines.ids).map { Change(hunk: $0, side: .theirs) }
        let all = (ourHunks + theirHunks).sorted {
            ($0.hunk.a.lowerBound, $0.hunk.a.upperBound) < ($1.hunk.a.lowerBound, $1.hunk.a.upperBound)
        }

        var output: [UInt16] = []
        output.reserveCapacity(max(ours.length, theirs.length))
        var conflicts: [Conflict] = []
        var baseLine = 0
        // Line deltas (side lines minus base lines) of the hunks already merged, per side.
        var ourShift = 0
        var theirShift = 0

        var index = 0
        while index < all.count {
            // Group hunks that overlap in base, or that insert at the same place.
            var group = [all[index]]
            var low = all[index].hunk.a.lowerBound
            var high = all[index].hunk.a.upperBound
            index += 1
            while index < all.count {
                let next = all[index].hunk.a
                let insertsHere = next.lowerBound == high && group.contains { $0.hunk.a.lowerBound == high }
                guard next.lowerBound < high || insertsHere else { break }
                low = min(low, next.lowerBound)
                high = max(high, next.upperBound)
                group.append(all[index])
                index += 1
            }

            output.append(contentsOf: baseLines.units(baseLine..<low))
            baseLine = high

            let ourGroup = group.filter { $0.side == .ours }
            let theirGroup = group.filter { $0.side == .theirs }
            let ourRange = sideRange(low: low, high: high, shift: ourShift, hunks: ourGroup)
            let theirRange = sideRange(low: low, high: high, shift: theirShift, hunks: theirGroup)
            ourShift += ourGroup.reduce(0) { $0 + $1.delta }
            theirShift += theirGroup.reduce(0) { $0 + $1.delta }

            let ourUnits = ourLines.units(ourRange)
            let theirUnits = theirLines.units(theirRange)
            if theirGroup.isEmpty || ourUnits == theirUnits {
                output.append(contentsOf: ourUnits)
            } else if ourGroup.isEmpty {
                output.append(contentsOf: theirUnits)
            } else {
                let start = output.count
                output.append(contentsOf: ourUnits)
                conflicts.append(Conflict(
                    base: string(baseLines.units(low..<high)),
                    ours: string(ourUnits),
                    theirs: string(theirUnits),
                    range: MarkdownRange(location: start, length: ourUnits.count)
                ))
            }
        }
        output.append(contentsOf: baseLines.units(baseLine..<baseLines.count))
        return Result(text: MarkdownText(units: output), conflicts: conflicts)
    }

    /// The lines of one side that stand for base lines `low..<high`. `shift` is that side's line delta
    /// from every hunk before this group.
    private static func sideRange(low: Int, high: Int, shift: Int, hunks: [Change]) -> Range<Int> {
        let start = low + shift
        let end = high + shift + hunks.reduce(0) { $0 + $1.delta }
        return start..<end
    }

    private static func string(_ units: ArraySlice<UInt16>) -> String {
        String(decoding: units, as: UTF16.self)
    }

    private enum Side { case ours, theirs }

    private struct Change {
        var hunk: SequenceDiff.Hunk
        var side: Side
        var delta: Int { hunk.b.count - hunk.a.count }
    }

    /// A text split into lines, each keeping its line break, so CRLF and a missing final newline survive.
    private struct Lines {
        let text: MarkdownText
        var starts: [Int] = []
        var ids: [Int] = []

        init(_ text: MarkdownText, ids table: inout [ArraySlice<UInt16>: Int]) {
            self.text = text
            let units = text.units
            var start = 0
            var position = 0
            while position < units.count {
                if units[position] == Unit.newline {
                    add(start..<(position + 1), table: &table)
                    start = position + 1
                }
                position += 1
            }
            if start < units.count {
                add(start..<units.count, table: &table)
            }
            starts.append(units.count)
        }

        private mutating func add(_ range: Range<Int>, table: inout [ArraySlice<UInt16>: Int]) {
            let line = text.units[range]
            let id: Int
            if let existing = table[line] {
                id = existing
            } else {
                id = table.count
                table[line] = id
            }
            starts.append(range.lowerBound)
            ids.append(id)
        }

        var count: Int { ids.count }

        func units(_ lines: Range<Int>) -> ArraySlice<UInt16> {
            guard !lines.isEmpty else { return [] }
            return text.units[starts[lines.lowerBound]..<starts[lines.upperBound]]
        }
    }
}
