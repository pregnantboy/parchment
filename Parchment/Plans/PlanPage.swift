import ParchmentAgent
import ParchmentCore
import SwiftUI

/// One feature's page. Until its first step starts it shows the comparison and the steps to
/// comment on; after that, where the work stands and what was decided.
struct PlanPage: View {
    let model: PlansModel
    let entry: PageLibrary.Entry

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Measured from outside: the comparison sets its columns by it, and a page that measured
        // itself would never get narrower again.
        GeometryReader { geometry in
            scroller(width: min(geometry.size.width - 2 * PlanLayout.sidePadding, PlanLayout.column))
        }
        // Text fades out under the bar instead of being cut off by it.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16)
                Color.black
            }
        }
    }

    private func scroller(width: Double) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                parts(width: width)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: model.openLine)
            }
            .scrollBounceBehavior(.basedOnSize)
            // What is scrolled to stops short of the window's edge.
            .safeAreaPadding(.bottom, 40)
            .onChange(of: model.jumpTarget) { _, line in
                guard let line else { return }
                withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(line, anchor: .center) }
                model.jumpTarget = nil
            }
            .task(id: threadLength) {
                // Near the bottom a comment box opens, or grows, out of sight.
                guard model.openLine != nil, (try? await Task.sleep(for: .milliseconds(260))) != nil else { return }
                withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(LineThread.id) }
            }
        }
    }

    private func parts(width: Double) -> some View {
        let page = entry.page
        return VStack(alignment: .leading, spacing: 40) {
            header(page)
            if page.isUnderReview {
                review(page, width: width)
            } else {
                progress(page, width: width)
            }
            PageNotes(model: model, page: page)
        }
        .frame(width: max(width, 0), alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(EdgeInsets(top: 20, leading: 0, bottom: 16, trailing: 0))
    }

    /// Changes with the open line and with each comment on it.
    private var threadLength: [Int] {
        model.openLine.map { [$0.hashValue, model.comments(on: $0).count] } ?? []
    }

    private func header(_ page: FeaturePage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.name)
                .font(.system(size: 28, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if let why = page.why {
                Text(why)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.softSecondary)
                    .lineSpacing(3)
                    .frame(maxWidth: 600, alignment: .leading)
            }
            if let state = model.conversation?.state {
                ClaudeState(state: state)
                    .padding(.top, 8)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func review(_ page: FeaturePage, width: Double) -> some View {
        let hint = model.openComments.isEmpty && model.openLine == nil ? "Click a line to comment" : nil
        if let approach = page.approach {
            PageSection(title: approach.question ?? "Approach", hint: hint) {
                if !approach.options.isEmpty {
                    ApproachTable(model: model, approach: approach, width: width)
                }
                if let note = approach.note {
                    Text(note)
                        .foregroundStyle(Color.softSecondary)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }
            }
        }
        if !page.steps.isEmpty {
            PageSection(title: "Steps", hint: page.approach == nil ? hint : nil) {
                StepList(model: model, page: page, isCommentable: true)
            }
        }
    }

    @ViewBuilder
    private func progress(_ page: FeaturePage, width: Double) -> some View {
        if !page.steps.isEmpty {
            ProgressCard(page: page, width: width, isWorking: model.isWorking(on: entry))
        }
        if !page.decisionsWithApproach.isEmpty {
            PageSection(title: "Decisions") {
                DecisionList(decisions: page.decisionsWithApproach, width: width)
            }
        }
        if !page.steps.isEmpty {
            let isFinished = page.status == .finished
            Fold(title: "Plan", detail: isFinished ? nil : "\(page.doneCount) of \(page.stepCount)") {
                StepList(model: model, page: page, isCommentable: !isFinished)
            }
        }
    }
}

/// What the conversation behind the page is up to.
private struct ClaudeState: View {
    let state: Mailbox.Conversation.State

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if state == .working {
                    WorkingRing(lineWidth: 2)
                } else {
                    Circle()
                        .fill(needsUser ? AnyShapeStyle(LinearGradient.softCoral) : AnyShapeStyle(Color.softFill))
                        .frame(width: 8, height: 8)
                }
            }
            .frame(width: 12, height: 12)
            Text(words)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(needsUser ? Color.softAccent : Color.softSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var needsUser: Bool { state == .asking || state == .permission }

    private var words: String {
        switch state {
        case .asking: "Claude is waiting for you"
        case .permission: "Claude asked something in the terminal"
        case .working: "Claude is working"
        case .quiet: "Claude has gone quiet"
        case .idle: "Claude is listening"
        case .stopped: "Claude was stopped"
        case .ended: "Claude is gone"
        }
    }
}

struct PageSection<Content: View>: View {
    let title: String
    var hint: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                PageHeading(title)
                if let hint {
                    Spacer(minLength: 0)
                    Text(hint)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.softSecondary)
                        .lineLimit(1)
                }
            }
            content
        }
    }
}

private struct PageHeading: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A heading that shows what is under it on a click.
struct Fold<Content: View, Accessory: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let content: () -> Content
    @ViewBuilder var accessory: () -> Accessory

    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { isOpen.toggle() }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        PageHeading(title)
                        if let detail {
                            Text(detail)
                                .monospacedDigit()
                                .foregroundStyle(Color.softSecondary)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .foregroundStyle(Color.softSecondary)
                    }
                    .frame(minHeight: 28)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(isOpen ? "Shown" : "Hidden")
                Spacer(minLength: 0)
                accessory()
            }
            if isOpen {
                content()
            }
        }
    }
}

extension Fold where Accessory == EmptyView {
    init(title: String, detail: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, detail: detail, content: content) { EmptyView() }
    }
}
