import ParchmentCore
import SwiftUI

/// The steps in order, numbered, with sub-steps indented under theirs.
struct StepList: View {
    let model: PlansModel
    let page: FeaturePage
    /// Until the work is finished, clicking a step opens its comment box.
    let isCommentable: Bool

    var body: some View {
        let numbers = page.stepNumbers
        VStack(alignment: .leading, spacing: 0) {
            ForEach(page.steps.indices, id: \.self) { index in
                StepRow(model: model, page: page, step: page.steps[index], index: index, number: numbers[index], isCommentable: isCommentable)
                    .padding(.leading, numbers[index] == nil ? PlanLayout.textInset : 0)
                    .id(FeaturePage.Line.step(index))
            }
        }
        // The first row's own padding would add to the space under the heading.
        .padding(.top, -4)
    }
}

private struct StepRow: View {
    let model: PlansModel
    let page: FeaturePage
    let step: PlanStep
    let index: Int
    let number: Int?
    let isCommentable: Bool

    @State private var isHovering = false

    private var line: FeaturePage.Line { .step(index) }
    private var isOpen: Bool { isCommentable && model.openLine == line }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isCommentable {
                Button {
                    model.toggle(line)
                } label: {
                    row
                }
                .buttonStyle(.plain)
                .onHover { isHovering = $0 }
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            } else {
                row
                    .accessibilityElement(children: .combine)
            }
            if isOpen {
                LineThread(model: model, page: page, line: line)
                    .padding(EdgeInsets(top: 6, leading: PlanLayout.textInset, bottom: 18, trailing: 0))
            }
        }
        .background {
            if isOpen {
                SoftFill(depth: .raised, shape: .rect(cornerRadius: 18))
                    .padding(.horizontal, -PlanLayout.bleed)
            }
        }
        .padding(.vertical, isOpen ? 8 : 0)
    }

    private var row: some View {
        HStack(alignment: .top, spacing: PlanLayout.textInset - PlanLayout.mark) {
            StepMark(state: step.taskState ?? .open, number: number, isSelected: isOpen)
                .overlay {
                    if step.taskState == .inProgress && model.isWorkingOnOpenPage {
                        WorkingRing(lineWidth: 1.5)
                            .padding(-4)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                PlanLineText(model: model, line: line, text: step.title)
                    .font(.system(size: 14, weight: isOpen ? .semibold : .regular))
                    .foregroundStyle(step.isChecked ? Color.softSecondary : Color.softInk)
                if !isOpen {
                    ForEach(model.comments(on: line)) { comment in
                        Text(comment.text)
                            .foregroundStyle(Color.softSecondary)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.top, 3.5)
            Spacer(minLength: 0)
        }
        .padding(.vertical, isOpen ? 16 : 7)
        .background {
            if isHovering && !isOpen {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.softHover)
                    .padding(.horizontal, -8)
            }
        }
        .contentShape(.rect)
    }
}

/// A round well with the step's number, or what became of it.
struct StepMark: View {
    let state: TaskState
    let number: Int?
    var isSelected = false
    var size = PlanLayout.mark

    private var isFilled: Bool { isSelected || state == .inProgress || state == .blocked }

    var body: some View {
        mark
            .font(.system(size: size / 2, weight: .semibold))
            .foregroundStyle(isFilled ? Color.white : state == .done ? Color.softAccent : Color.softSecondary)
            .frame(width: size, height: size)
            .background {
                if isFilled {
                    Circle().fill(LinearGradient.softCoral)
                } else {
                    SoftFill(depth: .sunkLow, shape: Circle())
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }

    @ViewBuilder
    private var mark: some View {
        switch state {
        case .done:
            Image(systemName: "checkmark")
        case .blocked:
            Image(systemName: "exclamationmark")
        case .open, .inProgress:
            if let number {
                Text(number, format: .number)
                    .monospacedDigit()
            } else {
                Circle()
                    .frame(width: 5, height: 5)
            }
        }
    }

    private var label: String {
        let name = number.map { "Step \($0)" } ?? "Sub-step"
        return switch state {
        case .open: name
        case .inProgress: "\(name), in progress"
        case .blocked: "\(name), waiting for you"
        case .done: "\(name), done"
        }
    }
}
