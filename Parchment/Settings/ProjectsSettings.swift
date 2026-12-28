import ParchmentAgent
import SwiftUI

/// The projects as rows to drag into order, rename, hide or remove.
struct ProjectsSettings: View {
    let model: PlansModel
    @Binding var renaming: String?
    @Binding var removing: PageLibrary.Project?

    @State private var drag: Drag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A row on its way to another place, which only counts once it's let go.
    private struct Drag {
        var id: String
        var start: Int
        var top: Double
        var order: [String]
    }

    private static let rowHeight = 44.0
    private static let mostRows = 9
    private static let space = "projects"

    var body: some View {
        let projects = shown
        VStack(alignment: .leading, spacing: 12) {
            Text("Projects")
                .font(.system(size: 14, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, PlanLayout.sidePadding - PlanLayout.windowButtonsLeading)
            Group {
                if projects.isEmpty {
                    Text("No projects yet")
                        .foregroundStyle(Color.softSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 64)
                } else {
                    ScrollView {
                        rows(projects)
                            .padding(4)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: Double(min(projects.count, Self.mostRows)) * Self.rowHeight + 8)
                }
            }
            .soft(.sunk, in: .rect(cornerRadius: 18))
            if let error = model.projectsError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.softAccent)
                    .padding(.horizontal, PlanLayout.sidePadding - PlanLayout.windowButtonsLeading)
            }
        }
    }

    private var shown: [PageLibrary.Project] {
        let projects = model.projects
        guard let drag else { return projects }
        let byID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        let dragged = drag.order.compactMap { byID[$0] }
        // One that came in meanwhile waits at the end.
        return dragged + projects.filter { !drag.order.contains($0.id) }
    }

    /// Each row stands at its own height, so one can leave its place while the others make room.
    private func rows(_ projects: [PageLibrary.Project]) -> some View {
        ZStack(alignment: .top) {
            ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                let isDragged = drag?.id == project.id
                ProjectRow(
                    model: model,
                    project: project,
                    isLifted: isDragged,
                    renaming: $renaming,
                    remove: { removing = project },
                    move: { move(project.id, by: $0) }
                )
                .frame(height: Self.rowHeight)
                .offset(y: isDragged ? drag?.top ?? 0 : Double(index) * Self.rowHeight)
                .animation(isDragged || reduceMotion ? nil : .snappy(duration: 0.22), value: index)
                .zIndex(isDragged ? 1 : 0)
                .accessibilitySortPriority(Double(projects.count - index))
                .gesture(dragging(project.id, in: projects))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .frame(height: Double(projects.count) * Self.rowHeight, alignment: .top)
        .coordinateSpace(.named(Self.space))
    }

    private func dragging(_ id: String, in projects: [PageLibrary.Project]) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                renaming = nil
                let order = drag?.order ?? projects.map(\.id)
                guard let start = drag?.start ?? order.firstIndex(of: id) else { return }
                let end = Double(order.count - 1) * Self.rowHeight
                let top = min(max(Double(start) * Self.rowHeight + value.translation.height, 0), end)
                var moved = order.filter { $0 != id }
                moved.insert(id, at: Int((top / Self.rowHeight).rounded()))
                drag = Drag(id: id, start: start, top: top, order: moved)
            }
            .onEnded { _ in
                guard let order = drag?.order else { return }
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                    model.arrange(order)
                    drag = nil
                }
            }
    }

    private func move(_ id: String, by step: Int) {
        var order = model.projects.map(\.id)
        guard let index = order.firstIndex(of: id), order.indices.contains(index + step) else { return }
        order.swapAt(index, index + step)
        model.arrange(order)
    }
}

private struct ProjectRow: View {
    let model: PlansModel
    let project: PageLibrary.Project
    let isLifted: Bool
    @Binding var renaming: String?
    let remove: () -> Void
    let move: (Int) -> Void

    @State private var isHovering = false

    private var name: String { model.name(of: project) }
    private var isHidden: Bool { model.isHidden(project) }
    private var isRenaming: Bool { renaming == project.id }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isHovering || isLifted ? Color.softSecondary : Color.softFaint)
                .frame(width: 14, height: 28)
                .contentShape(.rect)
                .pointerStyle(isLifted ? .grabActive : .grabIdle)
                .help("Drag to reorder")
                .accessibilityHidden(true)
                .padding(.trailing, 12)
            if isRenaming {
                NameField(name: name) { newName in
                    if let newName { model.rename(project, to: newName) }
                    if isRenaming { renaming = nil }
                }
            } else {
                Text(name)
                    .fontWeight(.medium)
                    .foregroundStyle(isHidden ? Color.softFaint : Color.softInk)
                    .lineLimit(1)
                    .frame(height: 28)
                    .contentShape(.rect)
                    .pointerStyle(.horizontalText)
                    .onTapGesture { renaming = project.id }
                    .help("Rename")
                    .accessibilityHint("Click to rename")
                Spacer(minLength: 12)
            }
            Text("\(project.entries.count)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(isHidden ? Color.softFaint : Color.softSecondary)
                .padding(.trailing, 8)
                .help(countText)
                .accessibilityLabel(countText)
            Button(isHidden ? "Show" : "Hide", systemImage: isHidden ? "eye.slash" : "eye") {
                model.setHidden(!isHidden, project)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(SoftIconStyle())
            .help(isHidden ? "Show in the list" : "Hide from the list")
            Button("Move to Trash", systemImage: "trash", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(SoftIconStyle())
                .help("Move to Trash\u{2026}")
        }
        .padding(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if isLifted {
                SoftFill(depth: .raisedLow, shape: .rect(cornerRadius: 14))
            } else if isHovering {
                RoundedRectangle(cornerRadius: 14).fill(Color.softHover)
            }
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .contextMenu { menu }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isHidden ? "\(name), hidden" : name)
        .accessibilityAction(named: "Rename") { renaming = project.id }
        .accessibilityAction(named: "Move Up") { move(-1) }
        .accessibilityAction(named: "Move Down") { move(1) }
    }

    @ViewBuilder
    private var menu: some View {
        Button("Rename") { renaming = project.id }
        Button(isHidden ? "Show" : "Hide") { model.setHidden(!isHidden, project) }
        Divider()
        Button("Move Up") { move(-1) }
        Button("Move Down") { move(1) }
        Divider()
        Button("Show in Finder") { model.showInFinder(project) }
        Button("Move to Trash\u{2026}", action: remove)
    }

    private var countText: String {
        project.entries.count == 1 ? "1 plan" : "\(project.entries.count) plans"
    }
}

/// The name as a field, in the very place the words stood.
private struct NameField: View {
    /// With nothing when the user changed their mind.
    let done: (String?) -> Void

    @State private var text: String
    @State private var isDone = false
    @FocusState private var isFocused: Bool

    init(name: String, done: @escaping (String?) -> Void) {
        _text = State(initialValue: name)
        self.done = done
    }

    var body: some View {
        TextField("Name", text: $text)
            .textFieldStyle(.plain)
            .fontWeight(.medium)
            .focused($isFocused)
            .onSubmit { finish(text) }
            .onExitCommand { finish(nil) }
            .onChange(of: isFocused) { _, isFocused in
                if !isFocused { finish(text) }
            }
            // Leaving by a click elsewhere takes the field away before it loses focus.
            .onDisappear { finish(text) }
            // Not on appear: the row is still changing, and then the field can't take the cursor.
            .task {
                try? await Task.sleep(for: .milliseconds(50))
                isFocused = true
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(Color.softAccent, lineWidth: 1.5)
            }
            .padding(.leading, -8)
            .padding(.trailing, 12)
    }

    private func finish(_ name: String?) {
        guard !isDone else { return }
        isDone = true
        done(name)
    }
}

/// Asks before a project's pages go to the Trash.
struct RemoveProjectSheet: View {
    let model: PlansModel
    let project: PageLibrary.Project
    let close: () -> Void

    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeading(title: "Move \u{201C}\(model.name(of: project))\u{201D} to the Trash?", text: error ?? text)
            SheetButtons {
                Button("Cancel", action: close)
                    .buttonStyle(SoftButtonStyle.sheet)
                    .keyboardShortcut(.cancelAction)
                Button("Move to Trash") {
                    do {
                        try model.remove(project)
                        close()
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
                .buttonStyle(SoftButtonStyle.sheetProminent)
            }
        }
        .softSheet()
    }

    private var text: String {
        let count = project.entries.count
        let plans = count == 1 ? "Its plan goes" : "Its \(count) plans go"
        let claude = model.isKept(project) ? " Claude is still working with one, and will stop updating it." : ""
        return "\(plans) with it. You can put it back from the Trash.\(claude)"
    }
}
