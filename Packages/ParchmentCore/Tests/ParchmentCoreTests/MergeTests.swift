import Testing
@testable import ParchmentCore

@Suite("Sequence diff and three-way merge")
struct MergeTests {
    private func merge(_ base: String, _ ours: String, _ theirs: String) -> ThreeWayMerge.Result {
        ThreeWayMerge.merge(base: MarkdownText(base), ours: MarkdownText(ours), theirs: MarkdownText(theirs))
    }

    private func text(_ result: ThreeWayMerge.Result) -> String {
        String(decoding: result.text.units, as: UTF16.self)
    }

    // MARK: SequenceDiff

    @Test func diffOfEqualSequencesIsEmpty() {
        #expect(SequenceDiff.hunks([1, 2, 3], [1, 2, 3]).isEmpty)
        #expect(SequenceDiff.hunks([Int](), []).isEmpty)
    }

    @Test func diffFindsReplacementsInsertionsAndDeletions() {
        let hunks = SequenceDiff.hunks([1, 2, 3, 4, 5], [1, 9, 3, 5, 6])
        #expect(hunks == [
            .init(a: 1..<2, b: 1..<2),
            .init(a: 3..<4, b: 3..<3),
            .init(a: 5..<5, b: 4..<5)
        ])
    }

    @Test func diffRebuildsTheTarget() {
        let a = Array("the quick brown fox jumps over the lazy dog".utf8)
        let b = Array("a quick red fox leaps over lazy dogs".utf8)
        var rebuilt: [UInt8] = []
        var next = 0
        for hunk in SequenceDiff.hunks(a, b) {
            rebuilt += a[next..<hunk.a.lowerBound]
            rebuilt += b[hunk.b]
            next = hunk.a.upperBound
        }
        rebuilt += a[next...]
        #expect(rebuilt == b)
    }

    @Test func diffPastTheEditLimitReportsOneHunk() {
        let hunks = SequenceDiff.hunks([0, 1, 2, 3, 9], [0, 4, 5, 6, 9], editLimit: 1)
        #expect(hunks == [.init(a: 1..<4, b: 1..<4)])
    }

    // MARK: Merge

    @Test func changesInDifferentLinesMergeCleanly() {
        let result = merge("a\nb\nc\nd\n", "A\nb\nc\nd\n", "a\nb\nc\nD\n")
        #expect(result.isClean)
        #expect(text(result) == "A\nb\nc\nD\n")
    }

    @Test func oneSideUnchangedTakesTheOther() {
        #expect(text(merge("a\n", "a\n", "b\n")) == "b\n")
        #expect(text(merge("a\n", "b\n", "a\n")) == "b\n")
    }

    @Test func bothSidesMakingTheSameChangeIsClean() {
        let result = merge("a\nb\nc\n", "a\nB\nc\n", "a\nB\nc\n")
        #expect(result.isClean)
        #expect(text(result) == "a\nB\nc\n")

        let partly = merge("a\nb\nc\nd\n", "a\nB\nc\nd\n", "a\nB\nc\nD\n")
        #expect(partly.isClean)
        #expect(text(partly) == "a\nB\nc\nD\n")
    }

    @Test func overlappingChangesKeepOursAndReportTheirs() {
        let result = merge("a\nb\nc\n", "a\nmine\nc\n", "a\nclaude\nc\n")
        #expect(text(result) == "a\nmine\nc\n")
        #expect(result.conflicts == [
            .init(base: "b\n", ours: "mine\n", theirs: "claude\n", range: MarkdownRange(location: 2, length: 5))
        ])
    }

    @Test func insertionsAtTheSamePlaceConflict() {
        let result = merge("a\nc\n", "a\nmine\nc\n", "a\nclaude\nc\n")
        #expect(text(result) == "a\nmine\nc\n")
        #expect(result.conflicts.count == 1)
        #expect(result.conflicts.first?.base == "")
        #expect(result.conflicts.first?.theirs == "claude\n")
    }

    @Test func insertionAfterTheOtherSidesChangeIsClean() {
        // Theirs rewrites line b; ours adds a line right after it.
        let result = merge("a\nb\nc\n", "a\nb\nnew\nc\n", "a\nB\nc\n")
        #expect(result.isClean)
        #expect(text(result) == "a\nB\nnew\nc\n")
    }

    @Test func deletionAgainstAnEditConflicts() {
        let result = merge("a\nb\nc\n", "a\nc\n", "a\nB\nc\n")
        #expect(text(result) == "a\nc\n")
        #expect(result.conflicts.map(\.theirs) == ["B\n"])
        #expect(result.conflicts.first?.range == MarkdownRange(location: 2, length: 0))
    }

    @Test func deletionsOnBothSidesInDifferentPlacesMerge() {
        let result = merge("a\nb\nc\nd\ne\n", "a\nc\nd\ne\n", "a\nb\nc\ne\n")
        #expect(result.isClean)
        #expect(text(result) == "a\nc\ne\n")
    }

    @Test func conflictRangesFollowEarlierMergedChanges() {
        // Theirs adds two lines at the top; both then change the last line differently.
        let result = merge("x\ny\n", "x\nmine\n", "new1\nnew2\nx\nclaude\n")
        #expect(text(result) == "new1\nnew2\nx\nmine\n")
        #expect(result.conflicts.first?.range == MarkdownRange(location: 12, length: 5))
    }

    @Test func windowsLineBreaksSurvive() {
        let result = merge("a\r\nb\r\nc\r\n", "A\r\nb\r\nc\r\n", "a\r\nb\r\nC\r\n")
        #expect(result.isClean)
        #expect(text(result) == "A\r\nb\r\nC\r\n")
    }

    @Test func missingFinalNewlineSurvives() {
        let result = merge("a\nb\nc", "A\nb\nc", "a\nb\nC")
        #expect(result.isClean)
        #expect(text(result) == "A\nb\nC")
    }

    @Test func addingTheFinalNewlineCountsAsChangingTheLastLine() {
        let result = merge("a\nb", "a\nb\n", "A\nb")
        #expect(result.isClean)
        #expect(text(result) == "A\nb\n")
    }

    @Test func emojiAndAccentsMergeByLine() {
        let result = merge("café\n🙂\nend\n", "café ☕️\n🙂\nend\n", "café\n🙂\nfin\n")
        #expect(result.isClean)
        #expect(text(result) == "café ☕️\n🙂\nfin\n")
    }

    @Test func claudeRewritingTheWholeFileGivesOneConflict() {
        let result = merge("a\nb\nc\n", "a\nB\nc\n", "x\ny\nz\n")
        #expect(text(result) == "a\nB\nc\n")
        #expect(result.conflicts.count == 1)
        #expect(result.conflicts.first?.theirs == "x\ny\nz\n")
    }

    // MARK: Line changes

    private func applySequentially(_ changes: [TextChange], to old: String, new: String) -> String {
        var units = Array(old.utf16)
        let newUnits = Array(new.utf16)
        for change in changes {
            units.replaceSubrange(change.oldRange.range, with: newUnits[change.newRange.range])
        }
        return String(decoding: units, as: UTF16.self)
    }

    @Test func lineChangesRebuildTheNewTextAndSpareTheMiddle() {
        let old = "top\nmiddle\nbottom\n"
        let new = "TOP line\nmiddle\nbottom!\n"
        let changes = TextChange.lineChanges(from: MarkdownText(old), to: MarkdownText(new))
        #expect(changes.count == 2)
        #expect(changes[0] == TextChange(oldRange: .init(location: 0, length: 3), newRange: .init(location: 0, length: 8)))
        // "bottom" ends at 22 in the new text; the "!" goes in there.
        #expect(changes[1] == TextChange(oldRange: .init(location: 22, length: 0), newRange: .init(location: 22, length: 1)))
        #expect(applySequentially(changes, to: old, new: new) == new)
    }

    @Test func lineChangesHandleInsertedAndDeletedLines() {
        let old = "a\nb\nc\nd\n"
        let new = "a\nnew\nb\nd\ne"
        let changes = TextChange.lineChanges(from: MarkdownText(old), to: MarkdownText(new))
        #expect(applySequentially(changes, to: old, new: new) == new)
        #expect(TextChange.lineChanges(from: MarkdownText(old), to: MarkdownText(old)).isEmpty)
    }
}
