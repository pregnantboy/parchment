import AppKit
import ParchmentAgent
import ParchmentCore
import SwiftUI

/// The tray on the right: the clicked line with its comments, or what else the page holds.
struct PlanInspector: View {
    let model: PlansModel
    let entry: PageLibrary.Entry

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let line = model.openLine {
                        about(line)
                    } else {
                        aboutPage
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let line = model.openLine {
                CommentBox(model: model, suggestions: suggestions(for: line))
                    // A new line gets an empty box with the cursor in it.
                    .id(line)
                    .padding(14)
            }
        }
        .soft(.sunk, in: .rect(cornerRadius: 20))
    }

    // MARK: One line

    @ViewBuilder
    private func about(_ line: FeaturePage.Line) -> some View {
        let page = entry.page
        VStack(alignment: .leading, spacing: 4) {
            Text(kind(of: line)).softHeading()
            Text(page.text(of: line) ?? "")
                .font(.system(size: 15, weight: .semibold))
                .textSelection(.enabled)
        }
        if case .cell(let option, _) = line, let name = page.text(of: .option(option)) {
            field("Option", name)
        }
        ForEach(model.comments(on: line)) { comment in
            CommentRow(comment: comment, status: model.statuses[comment.id]) { model.remove(comment) }
        }
    }

    private func kind(of line: FeaturePage.Line) -> String {
        switch line {
        case .step(let index): entry.page.stepNumbers[index].map { "Step \($0)" } ?? "Sub-step"
        case .option: "Option"
        case .cell(_, let criterion): entry.page.approach?.criteria[criterion] ?? ""
        }
    }

    private func suggestions(for line: FeaturePage.Line) -> [String] {
        switch line {
        case .step: ["Simpler", "Why?", "Drop it"]
        case .option(let index): index == entry.page.approach?.pick ? ["Why this one?"] : ["Go with this", "Why not?"]
        case .cell: ["Why?"]
        }
    }

    // MARK: The whole page

    @ViewBuilder
    private var aboutPage: some View {
        let page = entry.page
        Text(entry.name)
            .font(.system(size: 15, weight: .semibold))
        if let error = model.saveError {
            Text(error)
                .font(.system(size: 12))
                .foregroundStyle(Color.softAccent)
        }
        let answered = model.answeredComments
        if !answered.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Changed since you commented").softHeading()
                ForEach(answered) { comment in
                    CommentRow(comment: comment, showsQuote: true) { model.remove(comment) }
                }
            }
        }
        if let handoff = page.handoff, !handoff.body.isEmpty {
            NotesPart(title: "Handoff notes", text: handoff.body) { model.copy(handoff.body) }
        }
        ForEach(page.otherSections.filter { !$0.body.isEmpty }, id: \.self) { section in
            NotesPart(title: section.title, text: section.body) { model.copy(section.body) }
        }
    }

    private func field(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).softHeading()
            Text(text)
        }
    }
}

private struct CommentRow: View {
    let comment: PlanComment
    var status: Mailbox.Status?
    var showsQuote = false
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                if showsQuote {
                    Text(comment.quote)
                        .font(.system(size: 12))
                        .strikethrough()
                        .foregroundStyle(Color.softSecondary)
                }
                Text(comment.text)
                    .textSelection(.enabled)
                if let progress {
                    Text(progress)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.softSecondary)
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: 0)
            Button("Remove Comment", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.softSecondary)
                .frame(width: 18, height: 18)
                .contentShape(.rect)
                .help("Remove this comment")
        }
        .padding(EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 8))
        .soft(.raisedLow, in: .rect(cornerRadius: 14))
    }

    /// Claude's answer, or how far the comment has got.
    private var progress: String? {
        switch status {
        case nil: nil
        case .sent: "Sent"
        case .received(let reply): reply ?? "Claude has it"
        }
    }
}

/// Long notes stay folded, with a button to copy them without opening.
private struct NotesPart: View {
    let title: String
    let text: String
    let copy: () -> Void

    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).softHeading()
            HStack(spacing: 8) {
                Button(isOpen ? "Hide" : "Show") { isOpen.toggle() }
                    .buttonStyle(SoftButtonStyle())
                CopyButton(copy: copy) { Text("Copy") }
            }
            if isOpen {
                Text(text)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .soft(.sunkLow, in: .rect(cornerRadius: 12))
            }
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
        VStack(alignment: .leading, spacing: 10) {
            if let error = model.saveError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.softAccent)
            }
            HStack(alignment: .bottom, spacing: 4) {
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
                    .frame(width: 26, height: 26)
                    .background {
                        if !isEmpty { Circle().fill(LinearGradient.softCoralButton) }
                    }
                    .contentShape(.circle)
                    .disabled(isEmpty)
                    .help("Add comment (Return). Shift-Return starts a new line.")
            }
            .padding(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 4))
            .soft(.sunk, in: .rect(cornerRadius: 14))
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { model.addComment(suggestion) }
                        .buttonStyle(SoftButtonStyle(sidePadding: 11))
                }
            }
        }
        // Not on appear: the panel may still be sliding in, and then the field can't take the cursor.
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
