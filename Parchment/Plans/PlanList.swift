import ParchmentAgent
import ParchmentCore
import SwiftUI

/// Every feature, grouped by project, with finished ones folded away at the end.
struct PlanList: View {
    let model: PlansModel
    let hide: () -> Void

    @State private var showsFinished = false

    var body: some View {
        VStack(spacing: 0) {
            // On the same line as the window's own buttons, which sit on this panel.
            HStack {
                Spacer()
                Button("Hide Plans", systemImage: "sidebar.left", action: hide)
                    .labelStyle(.iconOnly)
                    .buttonStyle(SoftIconStyle())
                    .help("Hide Plans")
            }
            .padding(.trailing, 8)
            .frame(height: 2 * (PlanLayout.barHeight / 2 - PlanLayout.panelInset))
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(model.openProjects) { project in
                        Text(model.name(of: project))
                            .softLabel()
                            .accessibilityAddTraits(.isHeader)
                            .lineLimit(1)
                            .padding(EdgeInsets(top: 20, leading: 10, bottom: 6, trailing: 10))
                        ForEach(project.entries) { entry in
                            row(entry)
                        }
                    }
                    let finished = model.finished
                    if !finished.isEmpty {
                        finishedHeader
                        if isFinishedOpen {
                            ForEach(finished) { entry in
                                row(entry)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 0, leading: 10, bottom: 16, trailing: 10))
            }
            .scrollBounceBehavior(.basedOnSize)
            if !ClaudeConnection.shared.isConnected {
                Button {
                    ClaudeConnection.shared.confirmConnect()
                } label: {
                    Text("Connect to Claude Code")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SoftButtonStyle(height: 34))
                .help("Lets Claude write plans here, and gets your comments and approvals to it")
                .padding(16)
            }
        }
        .soft(.raised, in: .rect(cornerRadius: 20))
    }

    private var isFinishedOpen: Bool {
        showsFinished || model.entry?.page.status == .finished
    }

    private var finishedHeader: some View {
        Button {
            showsFinished.toggle()
        } label: {
            HStack(spacing: 6) {
                Text("Finished")
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(isFinishedOpen ? 90 : 0))
            }
            .softLabel()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isFinishedOpen ? "Shown" : "Hidden")
        .padding(EdgeInsets(top: 20, leading: 10, bottom: 6, trailing: 10))
    }

    private func row(_ entry: PageLibrary.Entry) -> some View {
        PlanListRow(entry: entry, isOpen: entry.url == model.selection, state: model.conversations[entry.url]?.state) {
            model.select(entry.url)
        }
        .contextMenu {
            if model.isInOrca(entry.url) {
                Button("Open in Orca", systemImage: "arrow.up.right") {
                    Task { await model.openInOrca(entry.url) }
                }
            }
        }
    }
}

private struct PlanListRow: View {
    let entry: PageLibrary.Entry
    let isOpen: Bool
    /// What the conversation behind it is up to.
    let state: Mailbox.Conversation.State?
    let open: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                mark
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
                Text(entry.name)
                    .fontWeight(isOpen ? .medium : .regular)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(needsUser ? Color.softAccent : Color.softSecondary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background {
                if isOpen {
                    SoftFill(depth: .sunk, shape: .rect(cornerRadius: 12))
                } else if isHovering {
                    RoundedRectangle(cornerRadius: 12).fill(Color.softHover)
                }
            }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(entry.name)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    private var isWorking: Bool { state == .working && entry.page.status != .finished }

    private var needsUser: Bool {
        if isWorking { return entry.page.status == .waiting }
        return entry.page.isUnderReview || entry.page.status == .waiting || state == .asking || state == .permission
    }

    /// A turning ring while Claude is at it, a coral dot where the user is needed, else how far the work is.
    @ViewBuilder
    private var mark: some View {
        let page = entry.page
        if isWorking {
            WorkingRing()
                .padding(1)
        } else if needsUser {
            Circle()
                .fill(LinearGradient.softCoral)
                .frame(width: 8, height: 8)
        } else if page.status == .finished {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.softSecondary)
        } else {
            let done = page.stepCount == 0 ? 0 : Double(page.doneCount) / Double(page.stepCount)
            Circle()
                .stroke(Color.softLine, lineWidth: 2.5)
                .overlay {
                    Circle()
                        .trim(from: 0, to: done)
                        .stroke(Color.softSecondary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(1.5)
        }
    }

    private var badge: String? {
        let page = entry.page
        if isWorking && page.isUnderReview { return "Planning" }
        if page.isUnderReview { return "Review" }
        if state == .asking || state == .permission { return "Waiting" }
        return switch page.status {
        case .waiting: "Waiting"
        case .working, .paused: "\(page.doneCount) of \(page.stepCount)"
        case .empty, .finished: nil
        }
    }
}
