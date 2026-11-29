import ParchmentCore
import SwiftUI

/// The panel on the right of a document: comment threads and suggestions, in the order their words
/// appear, with the one being written at the top.
struct CommentsPanel: View {
    static let width = 300.0

    let controller: EditorController

    @State private var showsResolved = false

    var body: some View {
        let store = controller.annotations
        // Read so the order follows the text as it moves.
        let _ = store.rangesRevision
        let annotations = store.annotations
        let open = annotations.threads.filter { !$0.isResolved }
        let resolved = annotations.threads.filter(\.isResolved)
        let items = ordered(open: open, suggestions: annotations.suggestions, store: store)

        VStack(alignment: .leading, spacing: 0) {
            header(count: open.count + annotations.suggestions.count)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if store.isReadOnly {
                        notice("These comments were saved by a newer version of Parchment and can\u{2019}t be shown here.")
                    }
                    if let draft = controller.draft {
                        DraftCard(controller: controller, draft: draft)
                    }
                    if items.isEmpty, controller.draft == nil, !store.isReadOnly {
                        notice("Select some words and choose Review > Add Comment (\u{2325}\u{2318}M) to leave a comment, or ask Claude to act on it.")
                    }
                    ForEach(items) { item in
                        switch item {
                        case .thread(let thread):
                            ThreadCard(controller: controller, thread: thread, isDetached: store.isDetached(thread.id))
                        case .suggestion(let suggestion):
                            SuggestionCard(controller: controller, suggestion: suggestion, isDetached: store.isDetached(suggestion.id))
                        }
                    }
                    if !resolved.isEmpty {
                        DisclosureGroup(isExpanded: $showsResolved) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(resolved) { thread in
                                    ThreadCard(controller: controller, thread: thread, isDetached: store.isDetached(thread.id))
                                }
                            }
                            .padding(.top, 8)
                        } label: {
                            Text("Resolved (\(resolved.count))")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.parchmentMuted)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.parchmentSidebar.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Comments")
    }

    private func header(count: Int) -> some View {
        HStack {
            Text(count == 0 ? "Comments" : "Comments \u{00B7} \(count)")
                .font(.system(size: 12, weight: .semibold, design: .serif))
                .textCase(.uppercase)
                .tracking(1.6)
                .foregroundStyle(Color.parchmentMuted)
            Spacer()
            Button("Add Comment", systemImage: "plus.bubble") {
                controller.beginDraft(.comment)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Comment on the selected words (\u{2325}\u{2318}M)")
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, design: .serif))
            .foregroundStyle(Color.parchmentMuted)
            .padding(.horizontal, 8)
    }

    enum Item: Identifiable {
        case thread(CommentThread)
        case suggestion(Suggestion)

        var id: String {
            switch self {
            case .thread(let thread): thread.id
            case .suggestion(let suggestion): suggestion.id
            }
        }
    }

    /// Detached items first (their words are gone), then the rest in the order their words appear.
    private func ordered(open: [CommentThread], suggestions: [Suggestion], store: AnnotationStore) -> [Item] {
        let items = open.map(Item.thread) + suggestions.map(Item.suggestion)
        return items.sorted { lhs, rhs in
            let left = store.range(of: lhs.id)?.location ?? -1
            let right = store.range(of: rhs.id)?.location ?? -1
            return left < right
        }
    }
}

// MARK: - Cards

private struct CardBackground: ViewModifier {
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.parchmentPaper, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? Color.parchmentAccent.opacity(0.7) : Color.parchmentRule, lineWidth: isSelected ? 1.5 : 1)
            }
    }
}

/// The quoted words a card is about.
private struct QuoteLine: View {
    let quote: String
    let isDetached: Bool
    var struck = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if isDetached {
                Text("These words are no longer in the document")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.parchmentAccent)
            }
            if !quote.isEmpty {
                Text(quote.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.system(size: 12, design: .serif).italic())
                    .strikethrough(struck)
                    .foregroundStyle(Color.parchmentMuted)
                    .lineLimit(3)
            }
        }
    }
}

private func authorName(_ author: AnnotationAuthor) -> String {
    switch author {
    case .person: "You"
    case .claudeCode: "Claude Code"
    case .claudeDesktop: "Claude"
    }
}

private func timeText(_ seconds: Double) -> String {
    Date(timeIntervalSince1970: seconds).formatted(.relative(presentation: .named))
}

private struct ThreadCard: View {
    let controller: EditorController
    let thread: CommentThread
    let isDetached: Bool

    @State private var reply = ""

    var body: some View {
        let store = controller.annotations
        VStack(alignment: .leading, spacing: 10) {
            QuoteLine(quote: thread.anchor.quote, isDetached: isDetached)

            ForEach(thread.comments) { comment in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(authorName(comment.author))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(comment.author.isClaude ? Color.parchmentAccent : Color.parchmentInk)
                        Text(timeText(comment.createdAt))
                            .font(.system(size: 11))
                            .foregroundStyle(Color.parchmentMuted)
                    }
                    Text(comment.body)
                        .font(.system(size: 13, design: .serif))
                        .foregroundStyle(Color.parchmentInk)
                        .textSelection(.enabled)
                }
                .contextMenu {
                    Button("Delete Comment", role: .destructive) {
                        store.deleteComment(comment.id, in: thread.id)
                    }
                }
            }

            if thread.isWaitingForClaude {
                HStack(spacing: 6) {
                    Image(systemName: "hourglass")
                    Text("Waiting for Claude")
                    Spacer()
                    Button("Copy Prompt") { controller.copyPromptForClaude() }
                        .buttonStyle(.borderless)
                        .help("Copy a line to paste into Claude, asking it to answer your comments")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.parchmentAccent)
            }

            if !thread.isResolved {
                TextField("Reply", text: $reply, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .serif))
                    .lineLimit(1...5)
                    .onSubmit(send)
            }

            HStack(spacing: 12) {
                Toggle(isOn: Binding(
                    get: { thread.toClaude },
                    set: { store.setToClaude(thread.id, $0) }
                )) {
                    Text("Ask Claude")
                }
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .help("Claude reads this comment, acts on it and replies here")
                Spacer()
                Button(thread.isResolved ? "Reopen" : "Resolve") {
                    store.setResolved(thread.id, !thread.isResolved)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .medium))
                Button("Delete", systemImage: "trash", role: .destructive) {
                    store.deleteThread(thread.id)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Delete this comment and its replies")
            }
        }
        .modifier(CardBackground(isSelected: controller.selectedAnnotationID == thread.id))
        .contentShape(Rectangle())
        .onTapGesture { controller.select(thread.id) }
        .opacity(thread.isResolved ? 0.75 : 1)
    }

    private func send() {
        let body = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        controller.annotations.reply(to: thread.id, body: body, author: .person)
        reply = ""
    }
}

private struct SuggestionCard: View {
    let controller: EditorController
    let suggestion: Suggestion
    let isDetached: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(suggestion.author == .person ? "You suggest" : "\(authorName(suggestion.author)) suggests")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(suggestion.author.isClaude ? Color.parchmentAccent : Color.parchmentInk)
                Text(timeText(suggestion.createdAt))
                    .font(.system(size: 11))
                    .foregroundStyle(Color.parchmentMuted)
            }
            QuoteLine(quote: suggestion.anchor.quote, isDetached: isDetached, struck: true)
            Text(suggestion.replacement.isEmpty ? "Delete these words" : suggestion.replacement.trimmingCharacters(in: .newlines))
                .font(.system(size: 13, design: .serif))
                .foregroundStyle(Color.parchmentInk)
                .italic(suggestion.replacement.isEmpty)
                .textSelection(.enabled)
                .lineLimit(12)
            if let note = suggestion.note, !note.isEmpty {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.parchmentMuted)
            }
            HStack {
                Button("Accept") { controller.accept(suggestion.id) }
                    .disabled(isDetached)
                    .help(isDetached ? "The words this suggestion replaces are gone" : "Put this text in the document")
                Button("Reject") { controller.reject(suggestion.id) }
            }
            .controlSize(.small)
        }
        .modifier(CardBackground(isSelected: controller.selectedAnnotationID == suggestion.id))
        .contentShape(Rectangle())
        .onTapGesture { controller.select(suggestion.id) }
    }
}

private struct DraftCard: View {
    let controller: EditorController
    let draft: AnnotationDraft

    @State private var text = ""
    @State private var toClaude = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(draft.kind == .comment ? "New comment" : "Suggest an edit")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.parchmentInk)
            QuoteLine(quote: draft.quote, isDetached: false, struck: draft.kind == .suggestion)
            TextField(draft.kind == .comment ? "Comment" : "Replace with", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .serif))
                .lineLimit(2...10)
                .focused($isFocused)
            if draft.kind == .comment {
                Toggle("Ask Claude to act on this", isOn: $toClaude)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
            }
            HStack {
                Spacer()
                Button("Cancel") { controller.draft = nil }
                    .keyboardShortcut(.cancelAction)
                Button(draft.kind == .comment ? "Comment" : "Suggest") {
                    controller.submitDraft(body: text, toClaude: toClaude)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.kind == .comment && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .controlSize(.small)
        }
        .modifier(CardBackground(isSelected: true))
        .onAppear {
            if draft.kind == .suggestion { text = draft.quote }
            isFocused = true
        }
        .onChange(of: draft) { _, new in
            text = new.kind == .suggestion ? new.quote : ""
            isFocused = true
        }
    }
}
