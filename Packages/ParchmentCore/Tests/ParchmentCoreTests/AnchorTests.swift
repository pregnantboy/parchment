import Testing
@testable import ParchmentCore

@Suite("Text anchors")
struct AnchorTests {
    private func anchor(_ quote: String, in string: String, nth: Int = 1) -> TextAnchor {
        let text = MarkdownText(string)
        let location = text.occurrences(of: Array(quote.utf16))[nth - 1]
        return TextAnchor(range: MarkdownRange(location: location, length: quote.utf16.count), in: text)
    }

    private func resolved(_ anchor: TextAnchor, in string: String) -> String? {
        let text = MarkdownText(string)
        return anchor.resolve(in: text).map { text.string(in: $0) }
    }

    @Test func capturesQuoteContextAndOffset() {
        let made = anchor("brown", in: "the quick brown fox")
        #expect(made.quote == "brown")
        #expect(made.prefix == "the quick ")
        #expect(made.suffix == " fox")
        #expect(made.offsetHint == 10)
    }

    @Test func contextIsCappedAndNeverSplitsSurrogates() {
        let long = String(repeating: "x", count: 50) + "🙂" + "target" + "🙂" + String(repeating: "y", count: 50)
        let made = anchor("target", in: long)
        #expect(made.prefix.utf16.count <= TextAnchor.contextLength)
        #expect(made.suffix.utf16.count <= TextAnchor.contextLength)
        #expect(!made.prefix.contains("\u{FFFD}"))

        // 31 units of x then an emoji: a 32-unit prefix would start in the middle of the emoji.
        let edge = "🙂" + String(repeating: "x", count: 31) + "target"
        let trimmed = anchor("target", in: edge)
        #expect(trimmed.prefix == String(repeating: "x", count: 31))
    }

    @Test func findsTheQuoteAfterEditsBeforeAndAfterIt() {
        let made = anchor("brown fox", in: "the quick brown fox jumps")
        #expect(resolved(made, in: "Intro.\n\nthe quick brown fox jumps") == "brown fox")
        #expect(resolved(made, in: "the quick brown fox jumps high") == "brown fox")
        #expect(resolved(made, in: "a slow brown fox") == "brown fox")
    }

    @Test func choosesTheRepeatByContext() {
        let string = "Owner: Ana\n\nOwner: Ben"
        let second = anchor("Owner", in: string, nth: 2)
        let text = MarkdownText("New line\n" + string)
        let range = second.resolve(in: text)
        #expect(range == MarkdownRange(location: 9 + 12, length: 5))
    }

    @Test func choosesTheRepeatNearestTheOffsetWhenContextTies() {
        let string = "aa x aa x aa"
        let third = TextAnchor(quote: "aa", prefix: "", suffix: "", offsetHint: 11)
        #expect(third.resolve(in: MarkdownText(string)) == MarkdownRange(location: 10, length: 2))
    }

    @Test func detachedWhenTheQuoteIsGone() {
        let made = anchor("brown", in: "the quick brown fox")
        #expect(resolved(made, in: "the quick red fox") == nil)
    }

    @Test func positionAnchorsFindTheirPlaceByContext() {
        let string = "## Goals\n\n## Risks\n"
        let text = MarkdownText(string)
        let position = TextAnchor(range: MarkdownRange(location: 10, length: 0), in: text)
        #expect(position.quote.isEmpty)

        let edited = MarkdownText("# Plan\n\n" + string)
        #expect(position.resolve(in: edited) == MarkdownRange(location: 18, length: 0))

        // The text after the position changed: fall back to the text before it.
        let changedAfter = MarkdownText("## Goals\n\n## Open risks\n")
        #expect(position.resolve(in: changedAfter) == MarkdownRange(location: 10, length: 0))
    }

    @Test func anchorsSurviveACodableRoundTrip() throws {
        let made = anchor("fox", in: "the quick brown fox")
        let decoded = try JSONRoundTrip.roundTrip(made)
        #expect(decoded == made)
    }

    // MARK: Tracker

    @Test func trackerShiftsRangesThroughEdits() {
        var tracker = AnchorTracker<String>()
        tracker.track("a", range: MarkdownRange(location: 10, length: 5))

        // Insert 3 units before.
        tracker.apply(TextChange(oldRange: .init(location: 0, length: 0), newRange: .init(location: 0, length: 3)))
        #expect(tracker.ranges["a"] == MarkdownRange(location: 13, length: 5))

        // Insert exactly at the start: pushed along.
        tracker.apply(TextChange(oldRange: .init(location: 13, length: 0), newRange: .init(location: 13, length: 2)))
        #expect(tracker.ranges["a"] == MarkdownRange(location: 15, length: 5))

        // Insert exactly at the end: stays outside.
        tracker.apply(TextChange(oldRange: .init(location: 20, length: 0), newRange: .init(location: 20, length: 4)))
        #expect(tracker.ranges["a"] == MarkdownRange(location: 15, length: 5))

        // Insert inside: grows.
        tracker.apply(TextChange(oldRange: .init(location: 17, length: 0), newRange: .init(location: 17, length: 1)))
        #expect(tracker.ranges["a"] == MarkdownRange(location: 15, length: 6))

        // Edit after: untouched.
        tracker.apply(TextChange(oldRange: .init(location: 30, length: 5), newRange: .init(location: 30, length: 0)))
        #expect(tracker.ranges["a"] == MarkdownRange(location: 15, length: 6))
    }

    @Test func trackerTrimsWhenTheStartOrEndIsDeleted() {
        var tracker = AnchorTracker<String>()
        tracker.track("a", range: MarkdownRange(location: 10, length: 10))

        // Delete 8..<13: the first 3 anchored units go, the range starts where the deletion was.
        tracker.apply(TextChange(oldRange: .init(location: 8, length: 5), newRange: .init(location: 8, length: 0)))
        #expect(tracker.ranges["a"] == MarkdownRange(location: 8, length: 7))

        // Replace 13..<20 (the last 2 units and 5 after) with 1 unit.
        tracker.apply(TextChange(oldRange: .init(location: 13, length: 7), newRange: .init(location: 13, length: 1)))
        #expect(tracker.ranges["a"] == MarkdownRange(location: 8, length: 5))
    }

    @Test func trackerDetachesWhenTheWholeRangeIsReplaced() {
        var tracker = AnchorTracker<String>()
        tracker.track("a", range: MarkdownRange(location: 5, length: 3))
        tracker.apply(TextChange(oldRange: .init(location: 4, length: 5), newRange: .init(location: 4, length: 9)))
        #expect(tracker.ranges["a"] == nil)
        #expect(tracker.detached == ["a"])
    }

    @Test func trackerResolvesAndRecapturesAnchors() {
        let text = MarkdownText("alpha beta gamma")
        var tracker = AnchorTracker<String>()
        tracker.resolve([
            "beta": TextAnchor(quote: "beta"),
            "gone": TextAnchor(quote: "delta")
        ], in: text)
        #expect(tracker.ranges["beta"] == MarkdownRange(location: 6, length: 4))
        #expect(tracker.detached == ["gone"])
        #expect(tracker.anchor(for: "beta", in: text)?.prefix == "alpha ")
    }
}
