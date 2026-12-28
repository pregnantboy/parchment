import Testing
@testable import ParchmentCore

@Suite("Plan steps")
struct PlanTests {
    private func steps(_ string: String) -> [PlanStep] {
        let text = MarkdownText(string)
        return PlanSteps.steps(in: MarkdownParser.lines(in: text), text: text)
    }

    @Test func tasksWinOverEverythingElse() {
        let found = steps("# Plan\n## Phase 1\n- [x] Parse **events**\n  - [ ] Nested task\n1. Not a step\n2. Nor this")
        #expect(found.map(\.title) == ["Parse events", "Nested task"])
        #expect(found.map(\.isChecked) == [true, false])
    }

    @Test func topLevelNumberedItemsWithoutTasks() {
        let found = steps("Intro\n1. Install\n   1. nested\n2. Configure\n3. Ship")
        #expect(found.map(\.title) == ["Install", "Configure", "Ship"])
        #expect(found.allSatisfy { $0.kind == .numbered })
    }

    @Test func oneNumberedItemIsNotAPlan() {
        #expect(steps("1. Only one\n\nSome text").isEmpty)
    }

    @Test func headingsNamedLikeStepsBeatOtherHeadings() {
        let found = steps("# Title\n## Context\n## Phase 1: Setup\n## Phase 2: Build\n## Notes")
        #expect(found.map(\.title) == ["Phase 1: Setup", "Phase 2: Build"])
    }

    @Test func numberedHeadingsCountAsSteps() {
        #expect(PlanSteps.looksLikeStep("1. Setup"))
        #expect(PlanSteps.looksLikeStep("2) Build"))
        #expect(PlanSteps.looksLikeStep("Milestone: beta"))
        #expect(!PlanSteps.looksLikeStep("2026 roadmap"))
        #expect(!PlanSteps.looksLikeStep("Stepping back"))
    }

    @Test func fallsBackToLevelTwoHeadings() {
        let found = steps("# Title\n## Context\n### Detail\n## Approach")
        #expect(found.map(\.title) == ["Context", "Approach"])
    }

    @Test func sectionsRunToTheNextStep() {
        let string = "## Phase 1\ntext\n## Phase 2\nmore"
        let found = steps(string)
        #expect(found.count == 2)
        #expect(found[0].section == MarkdownRange(location: 0, length: 16))
        #expect(found[1].section.upperBound == string.utf16.count)
        #expect(PlanSteps.index(of: 12, in: found) == 0)
        #expect(PlanSteps.index(of: 20, in: found) == 1)
    }

    @Test func startedStepsCountAsHalf() {
        #expect(PlanSegment.segments(for: steps("- [x] a\n- [/] b\n- [!] c\n- [ ] d")) == [
            .init(state: .done, fill: 1), .init(state: .inProgress, fill: 0.5),
            .init(state: .blocked, fill: 0), .init(state: .open, fill: 0)
        ])
    }

    @Test func subStepsFillTheirParent() {
        #expect(PlanSegment.segments(for: steps("- [ ] a\n  - [x] b\n  - [ ] c\n- [ ] d\n- [x] e\n  - [ ] left unticked")) == [
            .init(state: .inProgress, fill: 0.5), .init(state: .open, fill: 0), .init(state: .done, fill: 1)
        ])
        // All sub-steps ticked, parent not: nearly full, never full.
        #expect(PlanSegment.segments(for: steps("- [ ] a\n  - [x] b\n  - [x] c")) == [.init(state: .inProgress, fill: 0.9)])
        #expect(PlanSegment.segments(for: steps("- [ ] a\n  - [!] b\n  - [ ] c")) == [.init(state: .blocked, fill: 0)])
    }
}
