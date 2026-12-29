import ParchmentAgent
import ParchmentCore
import SwiftUI

/// The features Claude is working on, and the open one as a page to compare,
/// comment on and follow.
struct PlansWindow: View {
    static let id = "plans"

    let model: PlansModel

    @State private var width = 1080.0
    /// The list laid over the page while the window is too narrow to dock it.
    @State private var isListOver = false
    @AppStorage(PreferenceKey.showsPlanList) private var showsList = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable private var connection = ClaudeConnection.shared

    var body: some View {
        HStack(spacing: 0) {
            if isListDocked {
                list
                    .transition(.move(edge: .leading))
            }
            VStack(spacing: 0) {
                PlanToolbar(model: model, showList: canShowList ? { toggleList() } : nil)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .leading) {
            if isListOver {
                list
                    .transition(.move(edge: .leading))
            }
        }
        .background(Color.softSurface)
        .background { WindowButtons() }
        .foregroundStyle(Color.softInk)
        .font(.system(size: 13))
        .tint(Color.softAccent)
        .ignoresSafeArea()
        .frame(minWidth: 620, minHeight: 440)
        .onGeometryChange(for: Double.self) { proxy in
            Double(proxy.size.width)
        } action: { newWidth in
            width = newWidth
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: [isListDocked, isListOver])
        .onChange(of: isNarrow) { isListOver = false }
        .onChange(of: model.selection) { isListOver = false }
        .onExitCommand(perform: model.closeLine)
        .sheet(item: $connection.plansSheet) { sheet in
            ConnectSheet(sheet: sheet)
        }
        .alert(orcaTitle, isPresented: Bindable(model).hasOrcaProblem) {} message: {
            Text(model.orcaProblem == .missing ? "This conversation ran there." : "Its terminal and worktree may be closed.")
        }
        .task { await model.watch() }
    }

    private var orcaTitle: String {
        model.orcaProblem == .missing ? "Orca isn\u{2019}t on this Mac" : "Orca couldn\u{2019}t find this conversation"
    }

    @ViewBuilder
    private var content: some View {
        if let entry = model.entry {
            // A new page starts at its top, with its folds closed.
            PlanPage(model: model, entry: entry)
                .id(entry.id)
        } else if model.hasLoaded {
            PlansEmptyView(model: model)
        }
    }

    private var list: some View {
        PlanList(model: model, hide: toggleList)
            .frame(width: 244)
            .padding(PlanLayout.panelInset)
            .background {
                if isListOver {
                    // A click beside the list puts it away.
                    Color.black.opacity(0.22)
                        .frame(width: 4000)
                        .contentShape(.rect)
                        .onTapGesture { isListOver = false }
                        .accessibilityHidden(true)
                }
            }
    }

    // The list docks only where the page beside it keeps room for the options as rows, so the
    // comparison doesn't turn on its side when the list opens or the window gets smaller.
    private var isNarrow: Bool { width < 830 }
    private var isListDocked: Bool { !isNarrow && showsList && model.hasPlans }

    private var canShowList: Bool { !isListDocked && model.hasPlans }

    private func toggleList() {
        if isNarrow { isListOver.toggle() } else { showsList.toggle() }
    }
}
