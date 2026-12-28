/// One piece of a plan's progress bar: a top-level step, filled as its sub-steps are ticked.
public struct PlanSegment: Sendable, Equatable {
    public var state: TaskState
    /// 0...1
    public var fill: Double

    public init(state: TaskState, fill: Double) {
        self.state = state
        self.fill = fill
    }

    /// A started step with nothing else to go by counts as half done.
    private static let startedFill = 0.5
    /// An unticked step is never full, even with every sub-step ticked.
    private static let fullest = 0.9

    /// One segment per top-level step, in plan order.
    public static func segments(for steps: [PlanStep]) -> [PlanSegment] {
        // Each step's parent: the nearest step above it that is indented less.
        var children = [[Int]](repeating: [], count: steps.count)
        var roots: [Int] = []
        var stack: [Int] = []
        for index in steps.indices {
            while let last = stack.last, steps[last].indent >= steps[index].indent { stack.removeLast() }
            if let parent = stack.last { children[parent].append(index) } else { roots.append(index) }
            stack.append(index)
        }

        func segment(_ index: Int) -> PlanSegment {
            let state = steps[index].taskState ?? .open
            if state == .done { return PlanSegment(state: .done, fill: 1) }
            let parts = children[index].map(segment)
            guard !parts.isEmpty else {
                return PlanSegment(state: state, fill: state == .inProgress ? startedFill : 0)
            }
            let fill = min(parts.reduce(0) { $0 + $1.fill } / Double(parts.count), fullest)
            if state == .blocked { return PlanSegment(state: .blocked, fill: fill) }
            if state == .inProgress || parts.contains(where: { $0.state == .inProgress }) || fill > 0 {
                return PlanSegment(state: .inProgress, fill: fill)
            }
            return PlanSegment(state: parts.contains { $0.state == .blocked } ? .blocked : .open, fill: fill)
        }
        return roots.map(segment)
    }
}
