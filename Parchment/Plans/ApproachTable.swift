import ParchmentCore
import SwiftUI

/// The options next to each other, the picked one first and lifted off the page. Each option is a
/// row, or a column when there are too many things to compare or too little room.
struct ApproachTable: View {
    let model: PlansModel
    let approach: FeaturePage.Approach
    let width: Double

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            if optionsAreRows {
                rows
            } else {
                columns
            }
        }
        // Cells stretch to their row's height, so the grid itself must not.
        .fixedSize(horizontal: false, vertical: true)
        .backgroundPreferenceValue(PickedCellsKey.self) { cells in
            GeometryReader { geometry in
                if let first = cells.first {
                    let frame = cells.dropFirst().reduce(geometry[first]) { $0.union(geometry[$1]) }
                    SoftFill(depth: .raised, shape: .rect(cornerRadius: 20))
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
    }

    /// How much wider the column of names is than each column of facts beside it.
    private static let nameShare = 1.9
    /// Below this a fact of three or four words no longer fits on two lines.
    private static let narrowestFact = 88.0

    private var factWidth: Double { width / (Self.nameShare + Double(approach.criteria.count)) }
    private var optionsAreRows: Bool { factWidth >= Self.narrowestFact }

    private var order: [Int] {
        let pick = approach.pick
        return approach.options.indices.sorted { ($0 == pick ? 0 : 1, $0) < ($1 == pick ? 0 : 1, $1) }
    }

    @ViewBuilder
    private var rows: some View {
        let nameWidth = factWidth * Self.nameShare
        GridRow {
            corner(width: nameWidth)
            ForEach(approach.criteria.indices, id: \.self) { criterion in
                criterionLabel(criterion)
                    .padding(EdgeInsets(top: 0, leading: 10, bottom: 9, trailing: 6))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        ForEach(order, id: \.self) { option in
            GridRow {
                name(option)
                    .frame(width: nameWidth)
                ForEach(approach.criteria.indices, id: \.self) { criterion in
                    cell(option, criterion)
                }
            }
        }
    }

    @ViewBuilder
    private var columns: some View {
        GridRow {
            corner(width: 96)
            ForEach(order, id: \.self) { option in
                name(option)
            }
        }
        ForEach(approach.criteria.indices, id: \.self) { criterion in
            GridRow {
                criterionLabel(criterion)
                    .padding(EdgeInsets(top: 13, leading: 0, bottom: 13, trailing: 8))
                    .frame(width: 96, alignment: .leading)
                ForEach(order, id: \.self) { option in
                    cell(option, criterion)
                }
            }
        }
    }

    private func corner(width: Double) -> some View {
        Color.clear
            .frame(width: width, height: 1)
            .accessibilityHidden(true)
    }

    private func criterionLabel(_ criterion: Int) -> some View {
        Text(approach.criteria[criterion])
            .font(.system(size: 12))
            .foregroundStyle(Color.softSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func name(_ option: Int) -> some View {
        let isPicked = option == approach.pick
        // Beside the name in a row, above it in a column, where the name needs the width.
        let layout = optionsAreRows
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        return PlanLineButton(model: model, line: .option(option), isPicked: isPicked) {
            layout {
                if isPicked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(LinearGradient.softCoral, in: .circle)
                        .accessibilityLabel("Picked")
                }
                PlanLineText(model: model, line: .option(option), text: approach.options[option].name)
                    .font(.system(size: 14, weight: isPicked ? .semibold : .regular))
            }
        }
    }

    private func cell(_ option: Int, _ criterion: Int) -> some View {
        let line = FeaturePage.Line.cell(option: option, criterion: criterion)
        let isPicked = option == approach.pick
        let cells = approach.options[option].cells
        let cell = cells.indices.contains(criterion) ? cells[criterion] : nil
        let rulesOut = cell?.rulesOut ?? false
        return PlanLineButton(model: model, line: line, isPicked: isPicked, isSunk: rulesOut) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if rulesOut {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.softAccent)
                            .accessibilityLabel("Rules it out")
                    }
                    PlanLineText(model: model, line: line, text: cell?.text ?? "")
                        .fontWeight(isPicked || rulesOut ? .semibold : .regular)
                        .foregroundStyle(isPicked || rulesOut ? Color.softInk : Color.softSecondary)
                }
                if let durations = approach.durations(for: criterion) {
                    SoftBar(fill: durations[option], isAccented: isPicked)
                }
            }
        }
        .accessibilityHint(approach.criteria[criterion])
    }
}

/// Where the picked option's cells are, so one surface can be drawn under all of them.
/// (`PreferenceKey` alone is the app's own list of settings.)
private nonisolated struct PickedCellsKey: SwiftUI.PreferenceKey {
    static var defaultValue: [Anchor<CGRect>] { [] }

    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value += nextValue()
    }
}

/// A cell of the comparison: click it to comment.
private struct PlanLineButton<Label: View>: View {
    let model: PlansModel
    let line: FeaturePage.Line
    let isPicked: Bool
    var isSunk = false
    @ViewBuilder let label: () -> Label

    @State private var isHovering = false

    private var isOpen: Bool { model.openLine == line }

    var body: some View {
        Button {
            model.toggle(line)
        } label: {
            label()
                .multilineTextAlignment(.leading)
                .padding(EdgeInsets(top: 8, leading: 8, bottom: 9, trailing: 5))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background {
                    if isSunk {
                        SoftFill(depth: .sunk, shape: .rect(cornerRadius: 10))
                    } else if isHovering && !isOpen {
                        RoundedRectangle(cornerRadius: 10).fill(Color.softHover)
                    }
                }
                .overlay {
                    if isOpen {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(Color.softAccent, lineWidth: 1.5)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .padding(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
        .anchorPreference(key: PickedCellsKey.self, value: .bounds) { isPicked ? [$0] : [] }
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .id(line)
    }
}
