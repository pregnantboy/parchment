import ParchmentAgent
import ParchmentCore
import SwiftUI

/// One feature's page. Until its first step starts it shows the comparison and the steps to
/// comment on; after that, where the work stands and what was decided.
struct PlanPage: View {
    let model: PlansModel
    let entry: PageLibrary.Entry

    @State private var width = 600.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let page = entry.page
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let why = page.why {
                        Text(why)
                            .font(.system(size: 14))
                            .textSelection(.enabled)
                    }
                    if page.isUnderReview {
                        review(page)
                    } else {
                        progress(page)
                    }
                }
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(EdgeInsets(top: 10, leading: 22, bottom: 36, trailing: 22))
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: model.jumpTarget) { _, line in
                guard let line else { return }
                withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(line, anchor: .center) }
                model.jumpTarget = nil
            }
        }
        .onGeometryChange(for: Double.self) { proxy in
            Double(proxy.size.width)
        } action: { newWidth in
            width = min(newWidth, 904) - 44
        }
    }

    @ViewBuilder
    private func review(_ page: FeaturePage) -> some View {
        if let approach = page.approach {
            section(approach.question ?? "Approach") {
                if !approach.options.isEmpty {
                    ApproachTable(model: model, approach: approach, width: width)
                }
                if let note = approach.note {
                    Text(note)
                        .foregroundStyle(Color.softSecondary)
                        .textSelection(.enabled)
                }
            }
        }
        section("Steps") {
            StepList(model: model, page: page, isCommentable: true)
        }
    }

    @ViewBuilder
    private func progress(_ page: FeaturePage) -> some View {
        if !page.steps.isEmpty {
            ProgressCard(page: page)
        }
        if !page.decisionsWithApproach.isEmpty {
            section("Decisions") {
                DecisionTiles(decisions: page.decisionsWithApproach)
            }
        }
        if !page.steps.isEmpty {
            Fold(title: "Plan", detail: page.status == .finished ? nil : "\(page.doneCount) of \(page.stepCount)") {
                StepList(model: model, page: page, isCommentable: false)
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).softHeading()
            content()
        }
    }
}

/// A heading that shows what is under it on a click.
struct Fold<Content: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let content: () -> Content

    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .foregroundStyle(Color.softSecondary)
                    Text(title)
                        .fontWeight(.medium)
                    if let detail {
                        Text(detail)
                            .monospacedDigit()
                            .foregroundStyle(Color.softSecondary)
                    }
                }
                .frame(minHeight: 26)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Shown" : "Hidden")
            if isOpen {
                content()
            }
        }
    }
}
