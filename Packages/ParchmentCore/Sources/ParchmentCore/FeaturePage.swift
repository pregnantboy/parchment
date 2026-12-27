/// One feature's page: why it was started, how it is done, where it stands and what was decided.
///
/// Claude keeps the page as an ordinary Markdown file:
///
///     # Offline lists
///     > Lists go blank in the supermarket basement.
///     ## Approach
///     ## Steps
///     ## Decisions
///     ## Handoff
///
/// Reading never fails. A missing section is empty, and a section with another name ends up in
/// `otherSections`, so nothing in the file goes missing without a trace.
public struct FeaturePage: Hashable, Sendable {
    public var title: String?
    /// The quote under the title.
    public var why: String?
    public var approach: Approach?
    /// In file order. Sub-steps follow their step and have a larger `indent`.
    public var steps: [PlanStep]
    public var decisions: [Decision]
    /// Notes for the next conversation, as Markdown.
    public var handoff: Section?
    public var otherSections: [Section]

    /// Part of the file under one heading.
    public struct Section: Hashable, Sendable {
        public var title: String
        /// The Markdown under the heading, without the blank lines around it.
        public var body: String
        /// From the heading's line to the next section.
        public var range: MarkdownRange
    }

    /// The choice the feature hangs on, as a table with one column per option.
    public struct Approach: Hashable, Sendable {
        public var question: String?
        /// Anything else written around the table.
        public var note: String?
        /// What the options are compared on, one per row.
        public var criteria: [String]
        public var options: [Option]
        /// The option being built, or the one Claude suggests while the plan waits for approval.
        public var pick: Int?
    }

    public struct Option: Hashable, Sendable {
        public var name: String
        public var range: MarkdownRange
        /// One per criterion.
        public var cells: [Cell]
        public var isRuledOut: Bool { cells.contains(where: \.rulesOut) }
    }

    public struct Cell: Hashable, Sendable {
        public var text: String
        /// True for the cross that rules the option out.
        public var rulesOut: Bool
        public var range: MarkdownRange
    }

    public struct Decision: Hashable, Sendable {
        public enum Maker: Hashable, Sendable {
            case user
            case claude
        }

        public var question: String?
        public var answer: String
        /// Anything written after the answer, such as the reason.
        public var note: String?
        /// Nil when the page doesn't say who decided.
        public var maker: Maker?
        public var range: MarkdownRange
    }
}

// MARK: - Where the work stands

extension FeaturePage {
    /// The decisions, led by the option that won unless the page already lists it as one.
    public var decisionsWithApproach: [Decision] {
        guard let approach, let pick = approach.pick, let question = approach.question else { return decisions }
        let option = approach.options[pick]
        let name = option.name.lowercased()
        let isListed = decisions.contains { decision in
            // "On the phone" is "Save on the phone" too.
            let answer = decision.answer.lowercased()
            return decision.question == question || answer.contains(name) || name.contains(answer)
        }
        guard !isListed else { return decisions }
        return [Decision(question: question, answer: option.name, note: nil, maker: nil, range: option.range)] + decisions
    }

    public enum Status: Hashable, Sendable {
        /// No steps yet.
        case empty
        /// Something waits on the user. Claude may be working on another step meanwhile.
        case waiting
        case working
        /// Steps are left, but none is under way.
        case paused
        case finished
    }

    public var status: Status {
        if steps.isEmpty { return .empty }
        if !waiting.isEmpty { return .waiting }
        if !now.isEmpty { return .working }
        return next == nil ? .finished : .paused
    }

    /// The steps marked `[/]`. A step with a sub-step under way gives way to that sub-step.
    public var now: [PlanStep] { marked(.inProgress) }

    /// The steps marked `[!]`: they wait on the user.
    public var waiting: [PlanStep] { marked(.blocked) }

    /// The first step nobody has started.
    public var next: PlanStep? {
        smallestSteps.first { ($0.taskState ?? .open) == .open }
    }

    /// How many steps are done, counting sub-steps instead of the step they belong to.
    public var doneCount: Int { smallestSteps.count { $0.isChecked } }
    public var stepCount: Int { smallestSteps.count }

    private var smallestSteps: [PlanStep] {
        steps.indices.filter { !hasSubsteps($0) }.map { steps[$0] }
    }

    private func marked(_ state: TaskState) -> [PlanStep] {
        steps.indices.filter { index in
            steps[index].taskState == state && !substeps(of: index).contains { steps[$0].taskState == state }
        }.map { steps[$0] }
    }

    private func hasSubsteps(_ index: Int) -> Bool { !substeps(of: index).isEmpty }

    private func substeps(of index: Int) -> Range<Int> {
        var end = index + 1
        while end < steps.count, steps[end].indent > steps[index].indent { end += 1 }
        return (index + 1)..<end
    }
}
