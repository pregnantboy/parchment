import Testing
@testable import ParchmentCore

@Suite("Lines of a plan")
struct FeaturePageLinesTests {
    private let plan = FeaturePage(FeaturePageSamples.forReview)

    private func edited(_ old: String, _ new: String) -> FeaturePage {
        let source = FeaturePageSamples.forReview
        #expect(source.contains(old))
        let parts = source.split(separator: old, maxSplits: 1, omittingEmptySubsequences: false)
        return FeaturePage(String(parts[0]) + new + String(parts[1]))
    }

    @Test func aPlanIsUnderReviewUntilAStepStarts() {
        #expect(plan.isUnderReview)
        #expect(!edited("- [ ] Add a table", "- [/] Add a table").isUnderReview)
        #expect(!FeaturePage(FeaturePageSamples.offlineLists).isUnderReview)
        #expect(!FeaturePage("# Nothing yet").isUnderReview)
    }

    @Test func linesHaveTheirWords() {
        #expect(plan.text(of: .step(0)) == "Add a table for unsent edits")
        #expect(plan.text(of: .option(0)) == "Save on the phone")
        #expect(plan.text(of: .cell(option: 2, criterion: 1)) == "2 weeks")
        #expect(plan.text(of: .step(9)) == nil)
        #expect(plan.text(of: .cell(option: 0, criterion: 9)) == nil)
        #expect(plan.text(of: .cell(option: 9, criterion: 0)) == nil)
    }

    @Test func onlyOutermostStepsAreNumbered() {
        #expect(plan.stepNumbers == [1, 2, nil, 3, 4])
        #expect(plan.number(ofStep: 2) == 2)
        #expect(plan.number(ofStep: 3) == 3)
        #expect(FeaturePage("# Empty").stepNumbers == [])
        #expect(FeaturePage("# Empty").number(ofStep: 0) == nil)
    }

    @Test func theSamePageHasNoChanges() {
        #expect(plan.linesChanged(since: plan).isEmpty)
    }

    @Test func aRewrittenStepIsAChange() {
        let new = edited("Send edits when signal returns", "Send edits one at a time")
        #expect(new.linesChanged(since: plan) == [.step(3)])
    }

    @Test func aNewStepIsTheOnlyChangeWhenTheRestMovesDown() {
        let new = edited("- [ ] Add a table", "- [ ] Pick a name\n- [ ] Add a table")
        #expect(new.linesChanged(since: plan) == [.step(0)])
    }

    @Test func aSecondStepWithTheSameWordsIsNew() {
        let new = edited("- [ ] Test with", "- [ ] Send edits when signal returns\n- [ ] Test with")
        #expect(new.linesChanged(since: plan) == [.step(4)])
    }

    @Test func tickingAStepIsNotAChange() {
        #expect(edited("- [ ] Add a table", "- [x] Add a table").linesChanged(since: plan).isEmpty)
    }

    @Test func aRewrittenCellIsAChange() {
        #expect(edited("3 hours", "4 hours").linesChanged(since: plan) == [.cell(option: 1, criterion: 1)])
        #expect(edited("❌ Read only", "Read only").linesChanged(since: plan) == [.cell(option: 1, criterion: 0)])
    }

    @Test func aRenamedOptionKeepsItsCells() {
        #expect(edited("Keep the last copy", "Keep an old copy").linesChanged(since: plan) == [.option(1)])
    }

    @Test func switchingThePickMarksBothOptions() {
        let new = FeaturePage(FeaturePageSamples.forReview
            .split(separator: " (my pick)").joined()
            .split(separator: "Keep the last copy").joined(separator: "Keep the last copy (my pick)"))
        #expect(new.approach?.pick == 1)
        #expect(new.linesChanged(since: plan) == [.option(0), .option(1)])
    }

    @Test func aNewRowIsAllNew() {
        let new = edited("| Time to build", "| Cost | None | None | A server |\n| Time to build")
        #expect(new.linesChanged(since: plan) == [
            .cell(option: 0, criterion: 1), .cell(option: 1, criterion: 1), .cell(option: 2, criterion: 1)
        ])
    }

    @Test func anApproachThatAppearsIsNew() {
        let bare = FeaturePage("# A\n## Steps\n- [ ] One")
        let new = FeaturePage("# A\n## Approach\n| | X | Y |\n|---|---|---|\n| Work | a | b |\n## Steps\n- [ ] One")
        #expect(new.linesChanged(since: bare) == [.option(0), .option(1)])
        #expect(bare.linesChanged(since: new).isEmpty)
    }

    @Test(arguments: [
        ("2 days", 16.0), ("3 hours", 3), ("About an hour", 1), ("Half a day", 4), ("2–3 days", 24),
        ("1 to 2 weeks", 80), ("Two days", 16), ("30 min", 0.5), ("1.5h", nil), ("1.5 hrs", 1.5),
        ("2 days, plus testing", 16), ("A month", 160), ("Works fully", nil), ("After 2 days", nil),
        ("", nil), ("Days", nil), ("5 people", nil), ("Around 20 minutes", 1.0 / 3)
    ] as [(String, Double?)])
    func readsHowLongSomethingTakes(text: String, hours: Double?) {
        let found = FeaturePage.Approach.hours(in: text)
        #expect(found.map { ($0 * 1000).rounded() } == hours.map { ($0 * 1000).rounded() })
    }

    @Test func onlyRowsOfDurationsCompare() {
        #expect(plan.approach?.durations(for: 0) == nil)
        #expect(plan.approach?.durations(for: 1) == [0.2, 0.0375, 1])
        #expect(plan.approach?.durations(for: 7) == nil)
    }

    @Test func theOptionThatWonIsADecision() {
        #expect(plan.decisionsWithApproach.map(\.answer) == ["Save on the phone"])
        // These two already say so in their own words.
        let offline = FeaturePage(FeaturePageSamples.offlineLists)
        #expect(offline.decisionsWithApproach == offline.decisions)
        let print = FeaturePage(FeaturePageSamples.printLetter)
        #expect(print.decisionsWithApproach == print.decisions)
    }
}
