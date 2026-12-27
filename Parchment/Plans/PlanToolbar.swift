import ParchmentAgent
import SwiftUI

/// The bar above a plan. It stands in for the window's own title bar, so it also drags the window.
struct PlanToolbar: View {
    static let height = 58.0

    let model: PlansModel
    let leadingInset: Double
    let isListShown: Bool
    let isInspectorShown: Bool
    let toggleList: () -> Void
    let toggleInspector: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if !model.library.entries.isEmpty {
                iconButton(isListShown ? "Hide Plans" : "Show Plans", symbol: "sidebar.left", action: toggleList)
            }
            if let entry = model.entry {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                        .font(.system(size: 15, weight: .bold))
                    Text(subtitle(entry))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.softSecondary)
                }
                .lineLimit(1)
                .layoutPriority(1)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if entry.page.isUnderReview {
                    reviewButtons
                }
                moreMenu
                if entry.page.isUnderReview {
                    approveButton
                }
                iconButton(isInspectorShown ? "Hide Inspector" : "Show Inspector", symbol: "sidebar.right", action: toggleInspector)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.leading, leadingInset)
        .padding(.trailing, 14)
        .frame(height: Self.height)
        .background {
            Color.clear
                .contentShape(.rect)
                .gesture(WindowDragGesture())
                .allowsWindowActivationEvents()
        }
    }

    /// Whole words where they fit, else symbols with a count.
    private var reviewButtons: some View {
        let changes = model.changedLines.count
        let isLinked = model.conversation != nil
        let comments = isLinked ? model.unsentComments.count : model.openComments.count
        let verb = isLinked ? "Send" : "Copy"
        let title = comments == 1 ? "\(verb) Comment" : "\(verb) \(comments) Comments"
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                if changes == 0 && comments == 0 {
                    Text("Click a line to comment")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.softSecondary)
                }
                if changes > 0 {
                    changedButton { Text("\(changes) Changed") }
                }
                if comments > 0 {
                    commentsButton(isLinked) { Text(title) }
                }
            }
            .fixedSize()
            HStack(spacing: 10) {
                if changes > 0 {
                    changedButton {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(LinearGradient.softCoral)
                                .frame(width: 8, height: 8)
                            Text(changes, format: .number)
                        }
                    }
                    .accessibilityLabel("\(changes) Changed")
                }
                if comments > 0 {
                    commentsButton(isLinked) {
                        HStack(spacing: 5) {
                            Image(systemName: isLinked ? "paperplane" : "doc.on.doc")
                            Text(comments, format: .number)
                        }
                    }
                    .accessibilityLabel(title)
                }
            }
            .fixedSize()
        }
    }

    private func changedButton(@ViewBuilder label: () -> some View) -> some View {
        Button(action: model.jumpToChange, label: label)
            .buttonStyle(SoftButtonStyle(height: 34))
            .help("Go to the first line Claude changed")
    }

    /// New comments go to Claude by themselves. These were written while no conversation had the page.
    @ViewBuilder
    private func commentsButton(_ isLinked: Bool, @ViewBuilder label: () -> some View) -> some View {
        if isLinked {
            Button(action: model.sendComments, label: label)
                .buttonStyle(SoftButtonStyle(height: 34))
                .help("Send your comments to Claude")
        } else {
            CopyButton(height: 34, copy: model.copyComments, label: label)
                .help("Copy your comments to paste into Claude")
        }
    }

    /// The project, and what the conversation behind the page is up to.
    private func subtitle(_ entry: PageLibrary.Entry) -> String {
        let claude: String? = switch model.conversation?.state {
        case .asking: "Claude is waiting for you"
        case .working: "Claude is working"
        case .idle: "Claude is listening"
        case .stopped: "Claude was stopped"
        case .ended, nil: nil
        }
        return [entry.project, claude].compactMap(\.self).joined(separator: " \u{00B7} ")
    }

    private var moreMenu: some View {
        Menu {
            Button("Show in Finder", systemImage: "folder", action: model.showInFinder)
        } label: {
            Label("More", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .buttonStyle(SoftButtonStyle(height: 34, sidePadding: 0))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }

    private var approveButton: some View {
        Button(model.isApproving ? "Approved" : "Approve", action: model.approve)
            .buttonStyle(SoftButtonStyle(isProminent: true, height: 34))
            .fixedSize()
            .disabled(!model.canApprove)
            .help(approveHelp)
    }

    private var approveHelp: String {
        if model.canApprove { return "Tell Claude to build this plan" }
        if model.isApproving { return "Claude picks this up in a moment" }
        return switch model.conversation?.state {
        case nil, .ended: "No Claude Code conversation has this page. Run /parchment:start in one."
        case .stopped: "Claude was stopped. Write to it in the terminal first."
        case .working: "Claude is still working on the plan"
        case .asking, .idle: "Claude hasn\u{2019}t had all your comments yet"
        }
    }

    private func iconButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(SoftButtonStyle(height: 34, sidePadding: 0))
            .help(title)
    }
}

/// Shows a check for a moment, since the clipboard gives no sign of its own.
struct CopyButton<Label: View>: View {
    var height = 28.0
    let copy: () -> Void
    @ViewBuilder let label: Label

    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        Button {
            copy()
            copies += 1
        } label: {
            // The button keeps its size, so nothing beside it moves.
            label
                .opacity(isCopied ? 0 : 1)
                .overlay {
                    if isCopied {
                        Image(systemName: "checkmark")
                            .accessibilityLabel("Copied")
                    }
                }
        }
        .buttonStyle(SoftButtonStyle(height: height))
        .task(id: copies) {
            guard copies > 0 else { return }
            isCopied = true
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { isCopied = false }
        }
    }
}
