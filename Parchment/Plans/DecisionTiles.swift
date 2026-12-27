import ParchmentCore
import SwiftUI

/// What was decided, the answer large and the question small. A click shows why and by whom.
struct DecisionTiles: View {
    let decisions: [FeaturePage.Decision]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 16, alignment: .topLeading)], alignment: .leading, spacing: 16) {
            ForEach(decisions.indices, id: \.self) { index in
                DecisionTile(decision: decisions[index])
            }
        }
    }
}

private struct DecisionTile: View {
    let decision: FeaturePage.Decision

    @State private var isOpen = false

    var body: some View {
        if let reason {
            Button {
                isOpen.toggle()
            } label: {
                tile(reason: isOpen ? reason : nil)
            }
            .buttonStyle(.plain)
            .help(isOpen ? "Hide the reason" : "Show the reason")
        } else {
            tile(reason: nil)
        }
    }

    private func tile(reason: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let question = decision.question {
                Text(question)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.softSecondary)
            }
            Text(decision.answer)
                .font(.system(size: 15, weight: .semibold))
            if let reason {
                Text(reason)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.softSecondary)
                    .padding(.top, 5)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 13, trailing: 16))
        .soft(.raisedLow, in: .rect(cornerRadius: 18))
        .contentShape(.rect(cornerRadius: 18))
    }

    private var reason: String? {
        let maker: String? = switch decision.maker {
        case .user: "You decided."
        case .claude: "Claude decided."
        case nil: nil
        }
        // Notes follow the answer after a comma or in brackets, without their full stop.
        let note = decision.note.map { note in
            note.prefix(1).uppercased() + note.dropFirst() + (".!?".contains(note.last ?? ".") ? "" : ".")
        }
        let parts = [note, maker].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
