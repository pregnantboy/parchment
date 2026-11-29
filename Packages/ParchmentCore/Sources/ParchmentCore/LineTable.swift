/// A text split into lines, each keeping its line break, so CRLF and a missing final newline survive
/// a line-based diff or merge. Equal lines get equal ids, shared through `table` across texts.
struct LineTable {
    let text: MarkdownText
    /// The start of each line, plus the text's length at the end.
    private(set) var starts: [Int] = []
    private(set) var ids: [Int] = []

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

    /// The UTF-16 offset where line `index` starts (`count` gives the text's end).
    func start(of index: Int) -> Int { starts[index] }

    func units(_ lines: Range<Int>) -> ArraySlice<UInt16> {
        guard !lines.isEmpty else { return [] }
        return text.units[starts[lines.lowerBound]..<starts[lines.upperBound]]
    }
}

extension TextChange {
    /// The changes that turn `old` into `new`, one per changed run of lines, each trimmed to the
    /// characters that differ. They apply in order: each `oldRange` is in the text as the earlier
    /// changes left it, which is also where it sits in `new`.
    ///
    /// Unlike `between`, text the two versions share in the middle is left alone, so a caret, a
    /// selection or a comment there is not disturbed when someone else edits above and below it.
    public static func lineChanges(from old: MarkdownText, to new: MarkdownText) -> [TextChange] {
        guard old != new else { return [] }
        var table: [ArraySlice<UInt16>: Int] = [:]
        let oldLines = LineTable(old, ids: &table)
        let newLines = LineTable(new, ids: &table)
        var changes: [TextChange] = []
        for hunk in SequenceDiff.hunks(oldLines.ids, newLines.ids) {
            let oldPart = MarkdownText(units: Array(oldLines.units(hunk.a)))
            let newPart = MarkdownText(units: Array(newLines.units(hunk.b)))
            guard let inner = TextChange.between(old: oldPart, new: newPart) else { continue }
            let base = newLines.start(of: hunk.b.lowerBound)
            changes.append(TextChange(
                oldRange: MarkdownRange(location: base + inner.oldRange.location, length: inner.oldRange.length),
                newRange: MarkdownRange(location: base + inner.newRange.location, length: inner.newRange.length)
            ))
        }
        return changes
    }
}
