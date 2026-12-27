import ParchmentAgent
import ParchmentCore
import SwiftUI

/// Every feature, grouped by project, with finished ones folded away at the end.
struct PlanList: View {
    let model: PlansModel

    @State private var showsFinished = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.library.projects) { project in
                    Text(project.name)
                        .softHeading()
                        .lineLimit(1)
                        .padding(EdgeInsets(top: 12, leading: 9, bottom: 4, trailing: 9))
                    ForEach(project.entries) { entry in
                        row(entry)
                    }
                }
                let finished = model.library.finished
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
            .padding(EdgeInsets(top: 0, leading: 11, bottom: 14, trailing: 11))
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !ClaudeConnection.shared.isConnected {
                Button("Connect Claude Code\u{2026}", action: ClaudeConnection.shared.confirmConnect)
                    .buttonStyle(SoftButtonStyle())
                    .help("Lets Claude write plans here, and gets your comments and approvals to it")
                    .padding(12)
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
            HStack(spacing: 5) {
                Text("Finished")
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(isFinishedOpen ? 90 : 0))
            }
            .softHeading()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isFinishedOpen ? "Shown" : "Hidden")
        .padding(EdgeInsets(top: 16, leading: 9, bottom: 4, trailing: 9))
    }

    private func row(_ entry: PageLibrary.Entry) -> some View {
        PlanListRow(entry: entry, isOpen: entry.url == model.selection) {
            model.select(entry.url)
        }
    }
}

private struct PlanListRow: View {
    let entry: PageLibrary.Entry
    let isOpen: Bool
    let open: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Image(systemName: "doc.text")
                    .foregroundStyle(isOpen ? Color.softAccent : Color.softSecondary)
                Text(entry.name)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(.system(size: 11, weight: needsUser ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(needsUser ? Color.softAccent : Color.softSecondary)
                        .fixedSize()
                }
            }
            .padding(.leading, 9)
            .padding(.trailing, 11)
            .frame(height: 34)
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

    private var needsUser: Bool { entry.page.isUnderReview || entry.page.status == .waiting }

    private var badge: String? {
        let page = entry.page
        if page.isUnderReview { return "Read" }
        return switch page.status {
        case .waiting: "Waiting"
        case .working, .paused: "\(page.doneCount) of \(page.stepCount)"
        case .empty, .finished: nil
        }
    }
}
