import ParchmentCore
import SwiftUI

/// The words of one line, with a coral dot when Claude changed them and a bubble when the user
/// has commented on them.
struct PlanLineText: View {
    let model: PlansModel
    let line: FeaturePage.Line
    let text: String

    var body: some View {
        let isChanged = model.changedLines.contains(line)
        let comments = model.comments(on: line).count
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if isChanged {
                Circle()
                    .fill(LinearGradient.softCoral)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel("Changed")
                    .transition(.opacity)
            }
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            if comments > 0 {
                Image(systemName: "text.bubble.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.softAccent)
                    .accessibilityLabel(comments == 1 ? "1 comment" : "\(comments) comments")
            }
        }
    }
}
