import AppKit
import ParchmentCore
import SwiftUI

/// The options next to each other, the picked one first and lifted off the page. Each option is a
/// row, or a column when there are too many things to compare or too little room.
struct ApproachTable: View {
    let model: PlansModel
    let approach: FeaturePage.Approach
    let width: Double

    var body: some View {
        let widths = ColumnWidths(approach: approach, total: width) { PlanLineText.marksWidth(model, $0) }
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            if let widths {
                rows(widths)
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
                    // A row reaches past the page's edges, so its words stay in line with the others.
                    let bleed = widths == nil ? 0 : PlanLayout.bleed
                    SoftFill(depth: .raised, shape: .rect(cornerRadius: 18))
                        .frame(width: frame.width + 2 * bleed, height: frame.height)
                        .offset(x: frame.minX - bleed, y: frame.minY)
                }
            }
        }
    }

    private var order: [Int] {
        let pick = approach.pick
        return approach.options.indices.sorted { ($0 == pick ? 0 : 1, $0) < ($1 == pick ? 0 : 1, $1) }
    }

    /// Between two rows, but not beside the picked one, whose own edge is line enough.
    private func hasLine(above option: Int) -> Bool {
        let place = order.firstIndex(of: option) ?? 0
        return place > 0 && order[place - 1] != approach.pick
    }

    @ViewBuilder
    private func rows(_ widths: ColumnWidths) -> some View {
        GridRow(alignment: .bottom) {
            corner(width: widths.name)
            ForEach(approach.criteria.indices, id: \.self) { criterion in
                criterionLabel(criterion)
                    .padding(EdgeInsets(top: 0, leading: CellMetrics.leading, bottom: 10, trailing: 4))
                    .frame(width: widths.facts[criterion], alignment: .leading)
            }
        }
        ForEach(order, id: \.self) { option in
            if hasLine(above: option) {
                Rectangle()
                    .fill(Color.softLine)
                    .frame(height: 1)
                    .gridCellUnsizedAxes(.horizontal)
            }
            GridRow {
                name(option, vertical: option == approach.pick ? 17 : 13)
                    .frame(width: widths.name)
                ForEach(approach.criteria.indices, id: \.self) { criterion in
                    cell(option, criterion, vertical: option == approach.pick ? 17 : 13, bar: widths.bar(criterion))
                        .frame(width: widths.facts[criterion])
                }
            }
            if let line = openLine(where: { $0.option == option }) {
                thread(line)
                    .padding(.top, option == approach.pick ? 10 : 0)
            }
        }
    }

    @ViewBuilder
    private var columns: some View {
        GridRow {
            corner(width: 104)
            ForEach(order, id: \.self) { option in
                name(option, vertical: 14)
            }
        }
        if let line = openLine(where: { $0.criterion == nil }) {
            thread(line)
        }
        ForEach(approach.criteria.indices, id: \.self) { criterion in
            GridRow {
                criterionLabel(criterion)
                    .padding(EdgeInsets(top: CellMetrics.factTop + 11, leading: 0, bottom: 11, trailing: 8))
                    .frame(width: 104, alignment: .leading)
                ForEach(order, id: \.self) { option in
                    cell(option, criterion, vertical: 10, bar: nil)
                }
            }
            if let line = openLine(where: { $0.criterion == criterion }) {
                thread(line)
            }
        }
    }

    private func openLine(where isHere: (FeaturePage.Line) -> Bool) -> FeaturePage.Line? {
        model.openLine.flatMap { $0.option != nil && isHere($0) ? $0 : nil }
    }

    /// The comments on the open line, under the row it is in.
    private func thread(_ line: FeaturePage.Line) -> some View {
        LineThread(model: model, page: model.entry?.page, line: line)
            .padding(EdgeInsets(top: 8, leading: PlanLayout.textInset, bottom: 18, trailing: 0))
            .gridCellUnsizedAxes(.horizontal)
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

    private func name(_ option: Int, vertical: Double) -> some View {
        let isPicked = option == approach.pick
        return PlanLineButton(model: model, line: .option(option), isPicked: isPicked, vertical: vertical, reach: 8) {
            HStack(alignment: .top, spacing: PlanLayout.textInset - PlanLayout.mark) {
                Group {
                    if isPicked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: PlanLayout.mark, height: PlanLayout.mark)
                            .background(LinearGradient.softCoral, in: .circle)
                            .accessibilityLabel("Picked")
                    } else {
                        SoftFill(depth: .sunkLow, shape: Circle())
                            .frame(width: PlanLayout.mark, height: PlanLayout.mark)
                    }
                }
                PlanLineText(model: model, line: .option(option), text: approach.options[option].name)
                    .font(.system(size: 14, weight: isPicked ? .semibold : .regular))
                    .padding(.top, CellMetrics.nameTop)
            }
        }
    }

    private func cell(_ option: Int, _ criterion: Int, vertical: Double, bar: Double?) -> some View {
        let line = FeaturePage.Line.cell(option: option, criterion: criterion)
        let isPicked = option == approach.pick
        let cells = approach.options[option].cells
        let cell = cells.indices.contains(criterion) ? cells[criterion] : nil
        let rulesOut = cell?.rulesOut ?? false
        return PlanLineButton(model: model, line: line, isPicked: isPicked, vertical: vertical, reach: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PlanLineText(model: model, line: line, text: cell?.text ?? "")
                    .fixedSize(horizontal: bar != nil, vertical: false)
                    .fontWeight(isPicked || rulesOut ? .medium : .regular)
                    .foregroundStyle(isPicked || rulesOut ? Color.softInk : Color.softSecondary)
                    .overlay(alignment: .topLeading) {
                        // It hangs in the gap before the column, so the words still line up.
                        if rulesOut {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(Color.softAccent)
                                .frame(width: 12, height: 16)
                                .offset(x: -16)
                                .accessibilityLabel("Rules it out")
                        }
                    }
                if let bar, let durations = approach.durations(for: criterion) {
                    Spacer(minLength: 0)
                    SoftBar(fill: durations[option], isAccented: isPicked, height: 8)
                        .frame(width: bar)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
                }
            }
            .padding(EdgeInsets(top: CellMetrics.factTop, leading: CellMetrics.leading, bottom: 0, trailing: 4))
        }
        .accessibilityHint(approach.criteria[criterion])
    }
}

/// A first line of 14 or 13 points, centered on the 24 point mark beside it, on one baseline.
private enum CellMetrics {
    static let nameTop = 3.5
    static let factTop = 4.5
    /// Room before a fact for the cross that rules it out.
    static let leading = 20.0
}

/// How wide each column is with the options as rows: what its words need, then the bars, then an
/// even share of what is left. `nil` when even wrapped words don't fit.
private struct ColumnWidths {
    var name: Double
    var facts: [Double]
    private var bars: [Double?]

    private static let bar = 64.0
    private static let barGap = 16.0
    private static let widestName = 300.0
    private static let widestFact = 190.0

    /// - Parameter marks: the room the dot and the bubble after a line's words take.
    init?(approach: FeaturePage.Approach, total: Double, marks: (FeaturePage.Line) -> Double) {
        guard !approach.criteria.isEmpty else { return nil }
        let nameFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
        let factFont = NSFont.systemFont(ofSize: 13, weight: .medium)
        let labelFont = NSFont.systemFont(ofSize: 12)
        let nameInset = PlanLayout.textInset + 8
        let factInset = CellMetrics.leading + 4

        let names = approach.options.indices.map { Self.length(approach.options[$0].name, nameFont) + marks(.option($0)) }
        let wantedName = min((names.max() ?? 0) + nameInset, Self.widestName)
        let leastName = min(wantedName, max(150, (approach.options.map { Self.longestWord($0.name, nameFont) }.max() ?? 0) + nameInset))

        var wanted: [Double] = [], least: [Double] = [], times: [Double?] = []
        for criterion in approach.criteria.indices {
            let label = approach.criteria[criterion]
            var long = Self.length(label, labelFont), word = Self.longestWord(label, labelFont), time = 0.0
            for option in approach.options.indices where approach.options[option].cells.indices.contains(criterion) {
                let text = approach.options[option].cells[criterion].text
                let after = marks(.cell(option: option, criterion: criterion))
                time = max(time, Self.length(text, factFont) + after)
                word = max(word, Self.longestWord(text, factFont) + after)
            }
            long = max(long, time)
            wanted.append(min(long + factInset, Self.widestFact))
            least.append(min(wanted[criterion], max(word + factInset, 84)))
            times.append(approach.durations(for: criterion) == nil ? nil : time)
        }

        let sum = wantedName + wanted.reduce(0, +), leastSum = leastName + least.reduce(0, +)
        guard total >= leastSum else { return nil }
        name = wantedName
        facts = wanted
        if sum > total {
            let part = (total - leastSum) / (sum - leastSum)
            name = leastName + (wantedName - leastName) * part
            facts = zip(least, wanted).map { $0 + ($1 - $0) * part }
        } else {
            var left = total - sum
            for criterion in facts.indices {
                guard let time = times[criterion] else { continue }
                let more = min(max(time + Self.barGap + Self.bar + factInset - facts[criterion], 0), left)
                facts[criterion] += more
                left -= more
            }
            let share = left / Double(facts.count + 1)
            name += share
            facts = facts.map { $0 + share }
        }
        // A bar is left out where it would squeeze the words.
        bars = zip(facts, times).map { width, time in
            guard let time else { return nil }
            let room = width - factInset - time - Self.barGap
            return room >= 32 ? min(room, 88) : nil
        }
    }

    func bar(_ criterion: Int) -> Double? { bars[criterion] }

    private static func length(_ text: String, _ font: NSFont) -> Double {
        // A little over, since a line that is exactly as wide as its words can still wrap.
        ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
    }

    private static func longestWord(_ text: String, _ font: NSFont) -> Double {
        text.split(separator: " ").map { length(String($0), font) }.max() ?? 0
    }
}

extension FeaturePage.Line {
    fileprivate var option: Int? {
        switch self {
        case .option(let option), .cell(let option, _): option
        case .step: nil
        }
    }

    fileprivate var criterion: Int? {
        if case .cell(_, let criterion) = self { criterion } else { nil }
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
    let vertical: Double
    /// How far the highlight goes past the words on the left, where they start at the page's edge.
    var reach = 0.0
    @ViewBuilder let label: () -> Label

    @State private var isHovering = false

    private var isOpen: Bool { model.openLine == line }

    var body: some View {
        Button {
            model.toggle(line)
        } label: {
            label()
                .multilineTextAlignment(.leading)
                .frame(minHeight: PlanLayout.mark, alignment: .topLeading)
                .padding(.vertical, vertical)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background {
                    if isOpen || isHovering {
                        highlight
                            .padding(EdgeInsets(top: vertical - 8, leading: -reach, bottom: vertical - 8, trailing: 2))
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .anchorPreference(key: PickedCellsKey.self, value: .bounds) { isPicked ? [$0] : [] }
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .id(line)
    }

    @ViewBuilder
    private var highlight: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        if isOpen {
            shape.strokeBorder(Color.softAccent, lineWidth: 1.5)
        } else {
            shape.fill(Color.softHover)
        }
    }
}
