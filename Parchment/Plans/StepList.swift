import ParchmentCore
import SwiftUI

/// The steps in order, numbered, with sub-steps indented under theirs.
struct StepList: View {
    let model: PlansModel
    let page: FeaturePage
    /// While the plan is under review, clicking a step opens its comment box.
    let isCommentable: Bool

    var body: some View {
        let numbers = page.stepNumbers
        VStack(alignment: .leading, spacing: 0) {
            ForEach(page.steps.indices, id: \.self) { index in
                StepRow(model: model, step: page.steps[index], index: index, number: numbers[index], isCommentable: isCommentable)
                    .padding(.leading, numbers[index] == nil ? 36 : 0)
                    .id(FeaturePage.Line.step(index))
            }
        }
        // The marks line up with the text above, and the hover color reaches past them.
        .padding(.horizontal, -6)
    }
}

private struct StepRow: View {
    let model: PlansModel
    let step: PlanStep
    let index: Int
    let number: Int?
    let isCommentable: Bool

    @State private var isHovering = false

    private var line: FeaturePage.Line { .step(index) }
    private var isOpen: Bool { isCommentable && model.openLine == line }

    var body: some View {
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
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 12) {
            StepMark(state: step.taskState ?? .open, number: number, isSelected: isOpen)
            VStack(alignment: .leading, spacing: 3) {
                PlanLineText(model: model, line: line, text: step.title)
                    .font(.system(size: 14))
                    .foregroundStyle(step.isChecked ? Color.softSecondary : Color.softInk)
                if isCommentable {
                    ForEach(model.comments(on: line)) { comment in
                        Text(comment.text)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.softSecondary)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.top, 3)
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 10))
        .background {
            if isOpen {
                SoftFill(depth: .raisedLow, shape: .rect(cornerRadius: 14))
            } else if isHovering {
                RoundedRectangle(cornerRadius: 14).fill(Color.softHover)
            }
        }
        .contentShape(.rect(cornerRadius: 14))
    }
}

/// A round well with the step's number, or what became of it.
struct StepMark: View {
    let state: TaskState
    let number: Int?
    var isSelected = false
    var size = 24.0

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
