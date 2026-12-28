import ParchmentAgent
import ParchmentCore
import SwiftUI

/// Where the work stands once it has started: the step under way in large type, a bar per step,
/// what waits on the user and what comes next.
struct ProgressCard: View {
    let page: FeaturePage

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                StepMark(state: mark, number: current.flatMap(number), size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(current?.title ?? "All steps are done")
                        .font(.system(size: 20, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text(detail)
                        .foregroundStyle(Color.softSecondary)
                }
            }
            bars
            if !waitingElsewhere.isEmpty {
                part("Waiting for you", waitingElsewhere)
            }
            if let next = page.next, next != current {
                part("Next", [next])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 18, leading: 20, bottom: 18, trailing: 20))
        .soft(.raised, in: .rect(cornerRadius: 22))
    }

    /// The step under way, else the one that waits, else the one to start next.
    private var current: PlanStep? { page.now.first ?? page.waiting.first ?? page.next }

    /// Steps that wait on the user while Claude works on another.
    private var waitingElsewhere: [PlanStep] { page.waiting.filter { $0 != current } }

    private var mark: TaskState { current.map { $0.taskState ?? .open } ?? .done }

    private var detail: String {
        let total = page.stepNumbers.count { $0 != nil }
        let steps = total == 1 ? "1 step" : "\(total) steps"
        guard let current, let number = number(of: current) else { return steps }
        let place = "Step \(number) of \(total)"
        return switch current.taskState {
        case .inProgress: place
        case .blocked: "\(place), waiting for you"
        default: "\(place), not started"
        }
    }

    private func number(of step: PlanStep) -> Int? {
        page.steps.firstIndex(of: step).flatMap(page.number(ofStep:))
    }

    private var bars: some View {
        let progress = PlanProgress.make(steps: page.steps, todos: [], lastEdit: nil)
        return HStack(spacing: progress.segments.count > 12 ? 4 : 10) {
            ForEach(progress.segments.indices, id: \.self) { index in
                let segment = progress.segments[index]
                SoftBar(
                    fill: segment.state == .blocked ? max(segment.fill, 0.5) : segment.fill,
                    isAccented: segment.state == .inProgress || segment.state == .blocked,
                    height: progress.segments.count > 12 ? 14 : 26
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(page.doneCount) of \(page.stepCount) steps done")
    }

    private func part(_ title: String, _ steps: [PlanStep]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).softHeading()
            ForEach(steps) { step in
                Text(step.title)
                    .font(.system(size: 14))
                    .textSelection(.enabled)
            }
        }
    }
}
