import AppKit
import ParchmentAgent
import ParchmentCore
import SwiftUI

/// The comments on the open line, with Claude's answers and a box for the next one.
struct LineThread: View {
    static let id = "line-thread"

    let model: PlansModel
    let page: FeaturePage?
    let line: FeaturePage.Line

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.comments(on: line)) { comment in
                CommentRow(comment: comment, status: model.statuses[comment.id]) { model.remove(comment) }
            }
            CommentBox(model: model, suggestions: suggestions)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // A new line gets an empty box with the cursor in it.
        .id(line)
        .transition(.opacity)
        .id(Self.id)
    }

    private var suggestions: [String] {
        switch line {
        case .step: ["Simpler", "Why?", "Drop it"]
        case .option(let index): index == page?.approach?.pick ? ["Why this one?"] : ["Go with this", "Why not?"]
        case .cell: ["Why?"]
        }
    }
}

/// A comment, and under it Claude's answer or how far the comment has got.
struct CommentRow: View {
    let comment: PlanComment
    var status: Mailbox.Status?
    var showsQuote = false
    let remove: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "text.bubble.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.softAccent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if showsQuote {
                    Text(comment.quote)
                        .strikethrough()
                        .foregroundStyle(Color.softSecondary)
                }
                Text(comment.text)
                if let progress {
                    Text(progress)
                        .foregroundStyle(Color.softSecondary)
                }
            }
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            Spacer(minLength: 0)
            Button("Remove Comment", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isHovering ? Color.softInk : Color.softFaint)
                .frame(width: 24, height: 16)
                .contentShape(.rect)
                .help("Remove this comment")
        }
        .onHover { isHovering = $0 }
    }

    private var progress: String? {
        switch status {
        case nil: nil
        case .sent: "Sent"
        case .received(let reply): reply ?? "Claude has it"
        }
    }
}

/// Return adds the comment, Shift-Return starts a new line, Escape closes.
private struct CommentBox: View {
    @Bindable var model: PlansModel
    let suggestions: [String]

    @FocusState private var isFocused: Bool

    private var isEmpty: Bool {
        model.draft.allSatisfy(\.isWhitespace)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = model.saveError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.softAccent)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Comment for Claude", text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...8)
                    .focused($isFocused)
                    .onSubmit(add)
                    .onKeyPress(keys: [.return]) { press in
                        // A field only knows Option-Return as a new line. Most people try Shift-Return first.
                        guard press.modifiers.contains(.shift) else { return .ignored }
                        NSApp.sendAction(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
                        return .handled
                    }
                    .padding(.vertical, 6)
                Button("Add Comment", systemImage: "arrow.up", action: add)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isEmpty ? Color.softFaint : Color.white)
                    .frame(width: 28, height: 28)
                    .background {
                        if !isEmpty { Circle().fill(LinearGradient.softCoralButton) }
                    }
                    .contentShape(.circle)
                    .disabled(isEmpty)
                    .help("Add comment (Return). Shift-Return starts a new line.")
            }
            .padding(EdgeInsets(top: 5, leading: 14, bottom: 5, trailing: 5))
            .soft(.sunk, in: .rect(cornerRadius: 14))
            HStack(spacing: 10) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { model.addComment(suggestion) }
                        .buttonStyle(SoftButtonStyle())
                }
            }
        }
        // Not on appear: the page is still making room, and then the field can't take the cursor.
        .task {
            try? await Task.sleep(for: .milliseconds(50))
            isFocused = true
        }
    }

    private func add() {
        model.addComment(model.draft)
        // Return selects the field's text and may let go of it. The next comment starts here too.
        isFocused = true
    }
}
