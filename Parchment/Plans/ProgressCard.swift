import ParchmentCore
import SwiftUI

/// Where the work stands once it has started: the step under way in large type, a bar per step,
/// what waits on the user and what comes next.
struct ProgressCard: View {
    let page: FeaturePage
    let width: Double
    /// Claude is at it right now.
    let isWorking: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                Text(current?.title ?? "All steps are done")
                    .font(.system(size: 20, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Text(detail)
                    .monospacedDigit()
                    .foregroundStyle(Color.softSecondary)
            }
            bars
            if !parts.isEmpty {
                let layout = width >= 460
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: PlanLayout.halfGap))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
                layout {
                    ForEach(parts, id: \.title) { part in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(part.title).softLabel()
                            ForEach(part.steps) { row($0) }
                        }
                        .frame(width: width >= 460 ? PlanLayout.half(of: width) : nil, alignment: .leading)
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .softBleed(.raised, vertical: 22)
    }

    /// What waits on the user while Claude works on another step, and what comes after this one.
    private var parts: [(title: String, steps: [PlanStep])] {
        let next = [page.next].compactMap(\.self).filter { $0 != current }
        return [("Waiting for you", waitingElsewhere), ("Next", next)].filter { !$0.steps.isEmpty }
    }

    private func row(_ step: PlanStep) -> some View {
        HStack(alignment: .top, spacing: PlanLayout.textInset - PlanLayout.mark) {
            StepMark(state: step.taskState ?? .open, number: number(of: step))
            Text(step.title)
                .font(.system(size: 14))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3.5)
        }
    }

    /// The step under way, else the one that waits, else the one to start next.
    private var current: PlanStep? { page.now.first ?? page.waiting.first ?? page.next }

    /// Steps that wait on the user while Claude works on another.
    private var waitingElsewhere: [PlanStep] { page.waiting.filter { $0 != current } }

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
        let segments = PlanSegment.segments(for: page.steps)
        return HStack(spacing: segments.count > 12 ? 3 : 6) {
            ForEach(segments.indices, id: \.self) { index in
                let segment = segments[index]
                SoftBar(
                    fill: segment.state == .blocked ? max(segment.fill, 0.5) : segment.fill,
                    isAccented: segment.state == .inProgress || segment.state == .blocked,
                    height: 10
                )
                .overlay {
                    if isWorking && segment.state == .inProgress {
                        WorkingGlint(fill: segment.fill)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(page.doneCount) of \(page.stepCount) steps done")
    }
}
