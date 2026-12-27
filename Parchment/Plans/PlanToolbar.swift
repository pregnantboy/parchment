import SwiftUI

/// The bar above a plan. It stands in for the window's own title bar, so it also drags the window.
struct PlanToolbar: View {
    let model: PlansModel
    let leadingInset: Double
    let isListShown: Bool
    let isInspectorShown: Bool
    let toggleList: () -> Void
    let toggleInspector: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            iconButton(isListShown ? "Hide Plans" : "Show Plans", symbol: "sidebar.left", action: toggleList)
            if let entry = model.entry {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                        .font(.system(size: 15, weight: .bold))
                    Text(entry.project)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.softSecondary)
                }
                .lineLimit(1)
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
        .frame(height: 58)
        .background {
            Color.clear
                .contentShape(.rect)
                .gesture(WindowDragGesture())
                .allowsWindowActivationEvents()
        }
    }

    @ViewBuilder
    private var reviewButtons: some View {
        let changes = model.changedLines.count
        let comments = model.openComments.count
        if changes == 0 && comments == 0 {
            ViewThatFits(in: .horizontal) {
                Text("Click a line to comment")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.softSecondary)
                    .lineLimit(1)
                    .fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
        }
        if changes > 0 {
            Button("\(changes) Changed", action: model.jumpToChange)
                .buttonStyle(SoftButtonStyle(height: 34))
                .help("Go to the first line Claude changed")
        }
        if comments > 0 {
            CopyButton(title: comments == 1 ? "Copy Comment" : "Copy \(comments) Comments", height: 34, copy: model.copyComments)
                .help("Copy your comments to paste into Claude")
        }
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

/// Says "Copied" for a moment, since the clipboard gives no sign of its own.
struct CopyButton: View {
    let title: String
    var height = 28.0
    let copy: () -> Void

    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        Button(isCopied ? "Copied" : title) {
            copy()
            copies += 1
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
