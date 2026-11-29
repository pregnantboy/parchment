import Testing
@testable import ParchmentCore

@Suite("Typing reveal")
struct RevealScheduleTests {
    @Test func paceIsNinetyCharactersASecondCappedAtOnePointTwoSeconds() {
        #expect(RevealSchedule.duration(forLength: 90) == 1)
        #expect(RevealSchedule.duration(forLength: 45) == 0.5)
        #expect(RevealSchedule.duration(forLength: 400) == 1.2)
    }

    @Test func revealsFromTheStart() {
        var schedule = RevealSchedule()
        let added = schedule.add(MarkdownRange(location: 10, length: 90), at: 100)
        #expect(added)
        #expect(schedule.hiddenRanges(at: 100) == [MarkdownRange(location: 10, length: 90)])
        #expect(schedule.hiddenRanges(at: 100.5) == [MarkdownRange(location: 55, length: 45)])
        #expect(schedule.typingPoint(at: 100.5) == 55)
        #expect(schedule.hiddenRanges(at: 101).isEmpty)
        #expect(schedule.typingPoint(at: 101) == nil)
        #expect(schedule.reveals[0].time(ofCharacterAt: 45) == 100.5)
    }

    @Test func emptyAndHugeChangesAreNotRevealed() {
        var schedule = RevealSchedule()
        let empty = schedule.add(MarkdownRange(location: 0, length: 0), at: 0)
        let huge = schedule.add(MarkdownRange(location: 0, length: RevealSchedule.maximumLength + 1), at: 0)
        #expect(!empty)
        #expect(!huge)
        #expect(schedule.isEmpty)
    }

    @Test func overlappingRevealsEachKeepTheirOwnClock() {
        var schedule = RevealSchedule()
        schedule.add(MarkdownRange(location: 0, length: 90), at: 0)
        schedule.add(MarkdownRange(location: 200, length: 9), at: 0.5)
        #expect(schedule.hiddenRanges(at: 0.5) == [
            MarkdownRange(location: 45, length: 45),
            MarkdownRange(location: 200, length: 9)
        ])
        // The newest unfinished reveal has the caret.
        #expect(schedule.typingPoint(at: 0.55) == 204)
        #expect(schedule.typingPoint(at: 0.8) == 72)
    }

    @Test func pruningWaitsForTheLinger() {
        var schedule = RevealSchedule()
        schedule.add(MarkdownRange(location: 0, length: 9), at: 0)
        let early = schedule.prune(at: 0.2, linger: 0.6)
        #expect(early.isEmpty)
        let late = schedule.prune(at: 0.71, linger: 0.6)
        #expect(late == [MarkdownRange(location: 0, length: 9)])
        #expect(schedule.isEmpty)
    }

    @Test func typingInsideFinishesThatRevealOnly() {
        var schedule = RevealSchedule()
        schedule.add(MarkdownRange(location: 0, length: 90), at: 0)
        schedule.add(MarkdownRange(location: 200, length: 90), at: 0)
        schedule.finish(touching: MarkdownRange(location: 90, length: 0), at: 0.1)
        #expect(schedule.hiddenRanges(at: 0.1) == [MarkdownRange(location: 209, length: 81)])
        schedule.finishAll(at: 0.2)
        #expect(schedule.hiddenRanges(at: 0.2).isEmpty)
    }

    @Test func shiftsWithLaterChanges() {
        var schedule = RevealSchedule()
        schedule.add(MarkdownRange(location: 10, length: 5), at: 0)
        schedule.shift(by: TextChange(oldRange: .init(location: 0, length: 0), newRange: .init(location: 0, length: 3)))
        #expect(schedule.reveals[0].range == MarkdownRange(location: 13, length: 5))
        schedule.shift(by: TextChange(oldRange: .init(location: 15, length: 1), newRange: .init(location: 15, length: 4)))
        #expect(schedule.reveals[0].range == MarkdownRange(location: 13, length: 2 + 4 + 2))
        schedule.shift(by: TextChange(oldRange: .init(location: 12, length: 10), newRange: .init(location: 12, length: 0)))
        #expect(schedule.isEmpty)
    }
}
