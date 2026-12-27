import ParchmentCore
import SwiftUI

/// What was decided: the question, the answer, and who gave it. A click shows why.
struct DecisionList: View {
    let decisions: [FeaturePage.Decision]
    let width: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(decisions.indices, id: \.self) { index in
                if index > 0 {
                    Rectangle()
                        .fill(Color.softLine)
                        .frame(height: 1)
                }
                DecisionRow(decision: decisions[index], width: width)
            }
        }
        // The first row's own padding would add to the space under the heading.
        .padding(.top, -6)
    }
}

private struct DecisionRow: View {
    let decision: FeaturePage.Decision
    let width: Double

    @State private var isOpen = false
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if decision.note != nil {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { isOpen.toggle() }
            } label: {
                row
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help(isOpen ? "Hide the reason" : "Show the reason")
        } else {
            row
                .accessibilityElement(children: .combine)
        }
    }

    private var row: some View {
        // Halves, like the card above, so the answers and what comes next start on one line.
        let isWide = width >= 460
        let layout = isWide
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: PlanLayout.halfGap))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
        return HStack(alignment: .firstTextBaseline, spacing: 16) {
            layout {
                if let question = decision.question {
                    Text(question)
                        .foregroundStyle(Color.softSecondary)
                        .frame(width: isWide ? PlanLayout.half(of: width) : nil, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(decision.answer)
                            .font(.system(size: 14, weight: .semibold))
                        if decision.note != nil {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .rotationEffect(.degrees(isOpen ? 90 : 0))
                                .foregroundStyle(isHovering ? Color.softInk : Color.softSecondary)
                        }
                    }
                    if isOpen, let reason {
                        Text(reason)
                            .foregroundStyle(Color.softSecondary)
                            .lineSpacing(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let maker {
                Text(maker)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.softSecondary)
                    .fixedSize()
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 13)
        .contentShape(.rect)
    }

    private var maker: String? {
        switch decision.maker {
        case .user: "You"
        case .claude: "Claude"
        case nil: nil
        }
    }

    /// Notes follow the answer after a comma or in brackets, without their full stop.
    private var reason: String? {
        decision.note.map { note in
            note.prefix(1).uppercased() + note.dropFirst() + (".!?".contains(note.last ?? ".") ? "" : ".")
        }
    }
}
