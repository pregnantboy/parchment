import ParchmentAgent
import SwiftUI

/// The bar above a plan. It stands in for the window's own title bar, so it also drags the window.
struct PlanToolbar: View {
    let model: PlansModel
    /// Brings out the list, while it's hidden.
    let showList: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            if let showList {
                Button("Show Plans", systemImage: "sidebar.left", action: showList)
                    .labelStyle(.iconOnly)
                    .buttonStyle(SoftIconStyle())
                    .help("Show Plans")
            }
            if let entry = model.entry {
                place(entry)
                Spacer(minLength: 0)
                reviewButtons(changes: entry.page.isUnderReview ? model.changedLines.count : 0)
                if model.isInOrca(entry.url) {
                    orcaButton(entry.url)
                }
                moreMenu
                if entry.page.isUnderReview {
                    approveButton
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.leading, showList == nil ? PlanLayout.sidePadding : PlanLayout.windowButtonsLeading + PlanLayout.windowButtonsWidth + 10)
        .padding(.trailing, 20)
        .frame(height: PlanLayout.barHeight)
        .background {
            Color.clear
                .contentShape(.rect)
                .gesture(WindowDragGesture())
                .allowsWindowActivationEvents()
        }
    }

    /// Project, then plan. The project goes first where there's no room for both.
    private func place(_ entry: PageLibrary.Entry) -> some View {
        let name = Text(entry.name).fontWeight(.medium)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(model.projectName(of: entry))
                    .foregroundStyle(Color.softSecondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.softFaint)
                name
            }
            name
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// Whole words where they fit, else symbols with a count.
    private func reviewButtons(changes: Int) -> some View {
        let isLinked = model.conversation != nil
        let comments = isLinked ? model.unsentComments.count : model.commentsToCopy.count
        let verb = isLinked ? "Send" : "Copy"
        let title = comments == 1 ? "\(verb) Comment" : "\(verb) \(comments) Comments"
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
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
        .layoutPriority(1)
    }

    private func changedButton(@ViewBuilder label: () -> some View) -> some View {
        Button(action: model.jumpToChange, label: label)
            .buttonStyle(SoftButtonStyle(height: 32))
            .help("Go to the first line Claude changed")
    }

    /// New comments go to Claude by themselves. These were written while no conversation had the page.
    @ViewBuilder
    private func commentsButton(_ isLinked: Bool, @ViewBuilder label: () -> some View) -> some View {
        if isLinked {
            Button(action: model.sendComments, label: label)
                .buttonStyle(SoftButtonStyle(height: 32))
                .help("Send your comments to Claude")
        } else {
            CopyButton(height: 32, copy: model.copyComments, label: label)
                .help("Copy your comments to paste into Claude")
        }
    }

    /// To the terminal the conversation is in, where the user answers Claude.
    private func orcaButton(_ url: URL) -> some View {
        Button {
            Task { await model.openInOrca(url) }
        } label: {
            HStack(spacing: 6) {
                Text("Orca")
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold))
            }
            .fixedSize()
        }
        .buttonStyle(SoftButtonStyle(height: 32))
        .accessibilityLabel("Open in Orca")
        .help("Open this conversation\u{2019}s terminal in Orca")
    }

    private var moreMenu: some View {
        Menu {
            Button("Show in Finder", systemImage: "folder", action: model.showInFinder)
        } label: {
            Label("More", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .buttonStyle(SoftIconStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }

    private var approveButton: some View {
        Button(model.isApproving ? "Approved" : "Approve", action: model.approve)
            .buttonStyle(SoftButtonStyle(isProminent: true, height: 32, sidePadding: 16))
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
        case .permission: "Claude asked something in the terminal. Answer it there first."
        case .working, .quiet: "Claude is still working on the plan"
        case .asking, .idle: "Claude hasn\u{2019}t had all your comments yet"
        }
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
