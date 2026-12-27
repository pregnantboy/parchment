import Testing
@testable import ParchmentCore

@Suite("Feature pages")
struct FeaturePageTests {
    // MARK: - Whole pages

    @Test func readsAPageThatWaitsOnTheUser() throws {
        let page = FeaturePage(FeaturePageSamples.offlineLists)
        #expect(page.title == "Offline lists")
        #expect(page.why == "So lists still open in the supermarket basement.")
        #expect(page.status == .waiting)
        #expect(page.waiting.map(\.title) == ["Run make migrate-lists to add the new table"])
        #expect(page.now.isEmpty)
        #expect(page.next?.title == "Try it with two phones in flight mode")
        #expect(page.doneCount == 4)
        #expect(page.stepCount == 6)

        let approach = try #require(page.approach)
        #expect(approach.question == "Where does a list live while there's no signal?")
        #expect(approach.note == "Phones lose signal for minutes at a time.")
        #expect(approach.criteria == ["With no signal", "Work", "When it fails"])
        #expect(approach.options.map(\.name) == ["Save on the phone", "Keep the last copy"])
        #expect(approach.pick == 0)
        #expect(approach.options.map(\.isRuledOut) == [false, true])
        #expect(approach.options[1].cells[0].text == "\"Read only\" until it's back")

        #expect(page.decisions.map(\.maker) == [.user, .user, .claude, .claude])
        #expect(page.decisions[1].question == "Two people rename an item?")
        #expect(page.decisions[1].answer == "The newest name stays, after 5 seconds")
        #expect(page.decisions[3].answer == "A new unsent_edits table, so nothing is lost")
        #expect(page.handoff?.body.hasPrefix("- All code is done and committed on `offline`, not pushed.") == true)
        #expect(page.handoff?.body.hasSuffix("stays in the table and is sent again.") == true)
        #expect(page.otherSections.isEmpty)
    }

    @Test func readsAPageWhosePlanChanged() throws {
        let page = FeaturePage(FeaturePageSamples.trailSharing)
        let approach = try #require(page.approach)
        #expect(approach.options.map(\.name) == ["Send a file", "Send a link", "Show a code"])
        // "Your pick" in the link's column
        #expect(approach.pick == 1)
        #expect(approach.options.map(\.isRuledOut) == [true, false, true])
        #expect(approach.options[0].cells.last?.text == "Replaced by the link")
        #expect(page.decisions.count == 3)
        #expect(page.decisions[2].question == "Can MapView change?")
        #expect(page.decisions[2].answer == "Don't touch it")
        #expect(page.waiting.map(\.title) == ["Open a link on your own phone (you)"])
        #expect(page.next == nil)
    }

    @Test func readsAPageWithLetteredOptions() throws {
        let page = FeaturePage(FeaturePageSamples.printLetter)
        let approach = try #require(page.approach)
        #expect(approach.options.map(\.name) == ["A: Picture", "B: PDF pages"])
        #expect(approach.pick == 1)
        #expect(approach.note == "Going with B.")
        #expect(page.status == .working)
        #expect(page.now.map(\.title) == ["Add page numbers"])
        // Underscores and quotes inside names survive.
        #expect(page.steps[3].title == "Build the print_letter command")
        #expect(page.decisions[0].answer == "PDF pages, like save_page")
        #expect(page.decisions[1].question == "What does print_letter call the file?")
        #expect(page.decisions[1].answer == "\"Letter\" is enough")
    }

    // MARK: - Where the work stands

    private func steps(_ marks: String...) -> FeaturePage {
        FeaturePage("# F\n## Steps\n" + marks.joined(separator: "\n"))
    }

    @Test func statusFollowsTheBoxes() {
        #expect(steps().status == .empty)
        #expect(steps("- [ ] a").status == .paused)
        #expect(steps("- [x] a", "- [/] b").status == .working)
        #expect(steps("- [/] a", "- [!] b").status == .waiting)
        #expect(steps("- [x] a", "- [x] b").status == .finished)
    }

    @Test func subStepsSpeakForTheirStep() {
        let page = steps("- [/] Screen", "  - [x] Layout", "  - [/] Colours", "  - [ ] Motion", "- [ ] Ship")
        #expect(page.now.map(\.title) == ["Colours"])
        #expect(page.next?.title == "Motion")
        #expect(page.doneCount == 1)
        #expect(page.stepCount == 4)
        // Under way, but no sub-step has started yet.
        #expect(steps("- [/] Screen", "  - [ ] Layout").now.map(\.title) == ["Screen"])
    }

    @Test func numberedStepsCountAsNotStarted() {
        let page = steps("1. Install", "2. Configure")
        #expect(page.steps.map(\.title) == ["Install", "Configure"])
        #expect(page.next?.title == "Install")
        #expect(page.status == .paused)
    }

    @Test func aStepEndsWithItsSection() throws {
        let string = "# F\n## Steps\n- [ ] One\n- [ ] Two\n## Decisions\n- Q? **A** (you)"
        let page = FeaturePage(string)
        let text = MarkdownText(string)
        #expect(text.string(in: try #require(page.steps.first).section) == "- [ ] One\n")
        #expect(text.string(in: try #require(page.steps.last).section) == "- [ ] Two\n")
    }

    @Test func boxesOutsideTheStepsAreNotSteps() {
        let page = FeaturePage("# F\n## Steps\n- [x] a\n## Handoff\n- [ ] not a step\n```\n## Steps\n- [ ] nor this\n```")
        #expect(page.steps.map(\.title) == ["a"])
        #expect(page.status == .finished)
        #expect(page.handoff?.body.hasSuffix("- [ ] nor this\n```") == true)
    }

    // MARK: - Decisions

    private func decision(_ item: String) -> FeaturePage.Decision? {
        FeaturePage("# F\n## Decisions\n" + item).decisions.first
    }

    @Test func decisionsComeInSeveralShapes() {
        let plain = decision("- Which store? The phone (Claude)")
        #expect(plain?.question == "Which store?")
        #expect(plain?.answer == "The phone")
        #expect(plain?.maker == .claude)

        let boldQuestion = decision("- **Which store?** The phone (you).")
        #expect(boldQuestion?.question == "Which store?")
        #expect(boldQuestion?.answer == "The phone")
        #expect(boldQuestion?.maker == .user)

        let reasoned = decision("* Which store? **The phone**, because it works underground (you)")
        #expect(reasoned?.answer == "The phone")
        #expect(reasoned?.note == "because it works underground")

        let bare = decision("- Keep the old names")
        #expect(bare?.question == nil)
        #expect(bare?.answer == "Keep the old names")
        #expect(bare?.maker == nil)

        #expect(decision("- Which files? **Lists (all)**")?.maker == nil)
        #expect(decision("- ") == nil)
    }

    @Test func aWrappedDecisionIsOneDecision() {
        let page = FeaturePage("# F\n## Decisions\n- Two people rename an item?\n  **The newest name stays**\n  (you)\n- B? **C** (Claude)")
        #expect(page.decisions.count == 2)
        #expect(page.decisions[0].question == "Two people rename an item?")
        #expect(page.decisions[0].answer == "The newest name stays")
        #expect(page.decisions[0].maker == .user)
    }

    // MARK: - Approach

    private func approach(_ table: String) -> FeaturePage.Approach? {
        FeaturePage("# F\n## Approach\n" + table).approach
    }

    @Test func thePickNeedsASign() {
        #expect(approach("| | A | B |\n|---|---|---|\n| Time | 1 day | 2 days |")?.pick == nil)
        #expect(approach("| | A | B |\n|---|---|---|\n| Time | 1 day | ✗ 2 weeks |")?.pick == 0)
        #expect(approach("| | One | Two (picked) |\n|---|---|---|\n| Time | 1 day | 2 days |")?.pick == 1)
        #expect(approach("| | A | B |\n|---|---|---|\n| Time | ✗ 1 day | ✗ 2 weeks |")?.pick == nil)
    }

    @Test func theUsersAnswerDecidesThePick() {
        let page = FeaturePage("# F\n## Approach\nWhere to save?\n\n| | On the phone | On the server |\n|--|--|--|\n| Time | 1 day | 2 days |\n\n## Decisions\n- Where to save? **On the server, then sync** (you)")
        #expect(page.approach?.pick == 1)
    }

    @Test func tablesMayBeUneven() throws {
        let found = try #require(approach("| | A | B |\n|---|---|---|\n| Cost | low \\| fixed |\n| Speed | ❌️ slow | fast | extra |"))
        #expect(found.criteria == ["Cost", "Speed"])
        #expect(found.options[0].cells.map(\.text) == ["low | fixed", "slow"])
        #expect(found.options[0].isRuledOut)
        #expect(found.options[1].cells.map(\.text) == ["", "fast"])
        // Without the pipes at the edges
        #expect(approach("Work | A | B\n---|---|---\nTime | 1 | 2")?.options.map(\.name) == ["A", "B"])
    }

    @Test func anApproachWithoutATable() {
        let found = approach("Read the page once, then cache it.")
        #expect(found?.options.isEmpty == true)
        #expect(found?.note == "Read the page once, then cache it.")
        #expect(approach("\n") == nil)
    }

    // MARK: - Odd files

    @Test func aNewPageIsEmpty() {
        let page = FeaturePage("# Offline lists\n\n> \n\n## Steps\n\n## Decisions\n\n## Handoff\n")
        #expect(page.title == "Offline lists")
        #expect(page.why == nil)
        #expect(page.status == .empty)
        #expect(page.decisions.isEmpty)
        #expect(page.handoff?.body == "")
        #expect(page.stepCount == 0)
    }

    @Test func nothingIsLostWithoutATrace() {
        let page = FeaturePage("# F\n## Risks\nBattery\n## Handoff notes\nRead `a.ts`\n## Handoff\nAgain\n## Steps\n- [x] a\n## Steps\n- [ ] b")
        #expect(page.otherSections.map(\.title) == ["Risks", "Handoff"])
        #expect(page.otherSections.map(\.body) == ["Battery", "Again"])
        #expect(page.handoff?.body == "Read `a.ts`")
        #expect(page.steps.map(\.title) == ["a", "b"])
    }

    @Test func readsAnyText() {
        for string in ["", "\n", "#", "##", "|", "a | b\n--|--", "## Steps", "## Decisions\n- **", "> why\r\n## Steps\r\n- [x] a\r\n", "- [ ] loose", "## Approach\n||\n|-|\n||"] {
            _ = FeaturePage(string)
        }
        let windows = FeaturePage("# T\r\n> why\r\n## Steps\r\n- [/] a\r\n")
        #expect(windows.title == "T")
        #expect(windows.why == "why")
        #expect(windows.now.map(\.title) == ["a"])
    }

    /// Claude saves mid-edit, so a page can stop anywhere.
    @Test func aPageCutOffAnywhereStillReads() {
        let units = Array(FeaturePageSamples.trailSharing.utf16)
        for end in stride(from: 0, through: units.count, by: 7) {
            let page = FeaturePage(String(decoding: units[..<end], as: UTF16.self))
            #expect(page.stepCount <= 5)
        }
    }
}
