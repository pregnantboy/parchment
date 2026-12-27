import ParchmentAgent
import ParchmentCore
import SwiftUI

/// The features Claude is working on, and the open one as a page to compare,
/// comment on and follow.
struct PlansWindow: View {
    static let id = "plans"

    @State private var model = PlansModel()
    @State private var width = 1080.0
    /// Panels laid over the page while the window is too narrow to dock them.
    @State private var isListOver = false
    @State private var isInspectorOver = false
    @AppStorage(PreferenceKey.showsPlanList) private var showsList = true
    @AppStorage(PreferenceKey.showsPlanInspector) private var showsInspector = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The space the close, minimize and zoom buttons take up.
    private static let titleBarHeight = 40.0
    private static let windowButtonsWidth = 84.0
    private static let toolbarHeight = PlanToolbar.height

    var body: some View {
        HStack(spacing: 0) {
            if isListDocked {
                list(top: Self.titleBarHeight)
                    .transition(.move(edge: .leading))
            }
            VStack(spacing: 0) {
                PlanToolbar(
                    model: model,
                    leadingInset: isListDocked ? 22 : Self.windowButtonsWidth,
                    isListShown: isListDocked || isListOver,
                    isInspectorShown: isInspectorDocked || isInspectorOver,
                    toggleList: toggleList,
                    toggleInspector: toggleInspector
                )
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if isInspectorDocked, let entry = model.entry {
                PlanInspector(model: model, entry: entry)
                    .frame(width: 236)
                    .padding(EdgeInsets(top: 12, leading: 8, bottom: 12, trailing: 12))
                    .transition(.move(edge: .trailing))
            }
        }
        // Laid over the page but under the toolbar, so the buttons that hide them stay in reach.
        .overlay(alignment: .leading) {
            if isListOver {
                ZStack(alignment: .leading) {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture { isListOver = false }
                        .accessibilityHidden(true)
                    list(top: 6)
                }
                .padding(.top, Self.toolbarHeight)
                .transition(.move(edge: .leading))
            }
        }
        .overlay(alignment: .trailing) {
            if isInspectorOver, let entry = model.entry {
                PlanInspector(model: model, entry: entry)
                    .frame(width: 280)
                    .padding(12)
                    .background(Color.softSurface.shadow(.drop(color: .black.opacity(0.35), radius: 20, x: -12)))
                    .padding(.top, Self.toolbarHeight)
                    .transition(.move(edge: .trailing))
            }
        }
        .foregroundStyle(Color.softInk)
        .font(.system(size: 13))
        .background(Color.softSurface)
        .ignoresSafeArea()
        .frame(minWidth: 600, minHeight: 420)
        .onGeometryChange(for: Double.self) { proxy in
            Double(proxy.size.width)
        } action: { newWidth in
            width = newWidth
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: panels)
        .onChange(of: isNarrow) { isListOver = false }
        .onChange(of: isTight) { isInspectorOver = isTight && model.openLine != nil }
        .onChange(of: model.openLine) { _, line in showComments(on: line) }
        .onChange(of: model.selection) { isListOver = false }
        .onExitCommand(perform: model.closeLine)
        .task { await model.watch() }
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

    private func list(top: Double) -> some View {
        PlanList(model: model)
            .frame(width: 218)
            .padding(EdgeInsets(top: top, leading: 12, bottom: 12, trailing: 12))
    }

    // MARK: Panels

    // A panel docks only where the page beside it keeps room for the options as rows, so the
    // comparison doesn't turn on its side when a panel opens or the window gets smaller.
    private var isNarrow: Bool { width < 800 }
    private var isTight: Bool { width < 1056 }
    private var isListDocked: Bool { !isNarrow && showsList && !model.library.entries.isEmpty }
    private var isInspectorDocked: Bool { !isTight && showsInspector }
    private var panels: [Bool] { [isListDocked, isListOver, isInspectorDocked, isInspectorOver] }

    private func toggleList() {
        if isNarrow { isListOver.toggle() } else { showsList.toggle() }
    }

    private func toggleInspector() {
        if isTight { isInspectorOver.toggle() } else { showsInspector.toggle() }
        if !isInspectorDocked && !isInspectorOver { model.closeLine() }
    }

    /// The comment box is in the inspector, so clicking a line brings it out.
    private func showComments(on line: FeaturePage.Line?) {
        if isTight {
            isInspectorOver = line != nil
        } else if line != nil {
            showsInspector = true
        }
    }
}

private struct PlansEmptyView: View {
    let model: PlansModel
    private let connection = ClaudeConnection.shared

    private var hasPages: Bool { !model.library.entries.isEmpty }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.text")
                .font(.system(size: 26))
                .foregroundStyle(Color.softSecondary)
                .frame(width: 72, height: 72)
                .soft(.sunk, in: Circle())
                .accessibilityHidden(true)
            Text(hasPages ? "Pick a plan" : "No plans yet")
                .font(.system(size: 17, weight: .semibold))
            if !hasPages {
                if connection.isConnected {
                    Text("Run **/parchment:start** in Claude Code to make one.")
                        .foregroundStyle(Color.softSecondary)
                        .textSelection(.enabled)
                } else {
                    Text("Claude Code writes them, and you read them here.")
                        .foregroundStyle(Color.softSecondary)
                    Button("Connect to Claude Code\u{2026}", action: connection.confirmConnect)
                        .buttonStyle(SoftButtonStyle(isProminent: true, height: 34))
                }
                Button("Add Sample Plans", action: model.addSamples)
                    .buttonStyle(SoftButtonStyle(height: 34))
                    .help("Puts three made-up plans in ~/Parchment, in folders that start with Sample")
                if let error = model.samplesError {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.softAccent)
                }
            }
        }
        .padding(40)
    }
}
