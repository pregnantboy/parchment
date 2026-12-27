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
                    Text(entry.project)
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
        let comments = model.openComments.count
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
                    copyButton { Text(comments == 1 ? "Copy Comment" : "Copy \(comments) Comments") }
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
                    copyButton {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.on.doc")
                            Text(comments, format: .number)
                        }
                    }
                    .accessibilityLabel(comments == 1 ? "Copy Comment" : "Copy \(comments) Comments")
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

    private func copyButton(@ViewBuilder label: () -> some View) -> some View {
        CopyButton(height: 34, copy: model.copyComments, label: label)
            .help("Copy your comments to paste into Claude")
    }

    private var moreMenu: some View {
        Menu {
            Button("Open as Markdown", systemImage: "pencil.line", action: model.openAsMarkdown)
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

    /// Nothing carries an approval to Claude yet, so the button is only in its place.
    private var approveButton: some View {
        Button("Approve") {}
            .buttonStyle(SoftButtonStyle(isProminent: true, height: 34))
            .fixedSize()
            .disabled(true)
            .help("Approve the plan in the terminal for now")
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
