extension FeaturePage {
    public init(_ string: String) {
        let text = MarkdownText(string)
        self.init(lines: MarkdownParser.lines(in: text), text: text)
    }

    /// Reads a page from lines the editor has already parsed.
    public init(lines: [MarkdownLine], text: MarkdownText) {
        self = FeaturePageReader(lines: lines, text: text).page()
    }
}

/// Turns the lines of a feature page into its parts.
struct FeaturePageReader {
    let lines: [MarkdownLine]
    let text: MarkdownText

    /// The lines under one `##` heading, or the lines before the first one.
    private struct Block {
        var heading: MarkdownLine?
        var name: String
        var lines: ArraySlice<MarkdownLine>
    }

    private enum Role {
        case approach, steps, decisions, handoff
    }

    func page() -> FeaturePage {
        let (title, blocks) = split()
        var page = FeaturePage(title: title, why: nil, approach: nil, steps: [], decisions: [], handoff: nil, otherSections: [])

        for block in blocks {
            guard let heading = block.heading else {
                page.why = quote(in: block.lines)
                continue
            }
            switch role(of: block.name) {
            // A section written twice adds to the first one, or keeps its own place at the end.
            case .steps:
                page.steps += steps(in: block)
            case .decisions:
                page.decisions += decisions(in: block.lines)
            case .approach where page.approach == nil:
                page.approach = approach(in: block.lines)
            case .handoff where page.handoff == nil:
                page.handoff = section(block, heading: heading)
            default:
                page.otherSections.append(section(block, heading: heading))
            }
        }

        if let approach = page.approach {
            page.approach?.pick = pick(in: approach, decisions: page.decisions)
            for (index, option) in approach.options.enumerated() {
                if let label = pickLabel(in: option.name) {
                    page.approach?.options[index].name = String(option.name.dropLast(label.count)).trimmed()
                }
            }
        }
        return page
    }

    // MARK: - Sections

    /// The first `#` heading is the title. Every other `#` or `##` heading starts a section;
    /// deeper ones belong to the section they are in.
    private func split() -> (title: String?, blocks: [Block]) {
        var title: String?
        var blocks: [Block] = []
        var start = lines.startIndex
        var open = Block(heading: nil, name: "", lines: [])

        func close(at end: Int) {
            open.lines = lines[start..<max(start, end)]
            blocks.append(open)
        }

        for index in lines.indices {
            guard case .heading(let level) = lines[index].kind, level <= 2 else { continue }
            let name = plain(lines[index].contentRange)
            if level == 1, title == nil, open.heading == nil {
                title = name.isEmpty ? nil : name
                start = index + 1
                continue
            }
            close(at: index)
            open = Block(heading: lines[index], name: name, lines: [])
            start = index + 1
        }
        close(at: lines.endIndex)
        return (title, blocks)
    }

    private func role(of name: String) -> Role? {
        let words = name.lowercased().split { !$0.isLetter }.map(String.init)
        return switch words.first {
        case "approach", "approaches": .approach
        case "steps", "step", "plan": .steps
        case "decisions", "decision", "decided": .decisions
        case "handoff", "handover": .handoff
        case "hand": words.dropFirst().first == "off" ? .handoff : nil
        default: nil
        }
    }

    private func section(_ block: Block, heading: MarkdownLine) -> FeaturePage.Section {
        let end = block.lines.last?.fullRange.upperBound ?? heading.fullRange.upperBound
        return FeaturePage.Section(
            title: block.name,
            body: body(of: block.lines),
            range: MarkdownRange(heading.range.location..<end)
        )
    }

    private func body(of lines: ArraySlice<MarkdownLine>) -> String {
        guard let first = lines.first(where: { $0.kind != .blank }),
              let last = lines.last(where: { $0.kind != .blank }) else { return "" }
        return text.string(in: MarkdownRange(first.range.location..<last.range.upperBound))
    }

    private func quote(in lines: ArraySlice<MarkdownLine>) -> String? {
        let quoted = lines.drop { $0.kind != .quote }.prefix { $0.kind == .quote || $0.isContinuation }
        return joined(quoted).nonEmpty
    }

    // MARK: - Steps

    private func steps(in block: Block) -> [PlanStep] {
        let end = block.lines.last?.fullRange.upperBound ?? 0
        let isListItem: (MarkdownLine) -> Bool = { $0.kind.isListLike }
        return PlanSteps.steps(in: block.lines.filter(isListItem), text: text).map { step in
            var step = step
            // `PlanSteps` drops every underscore, which would turn `print_letter` into "printletter".
            if let index = block.lines.firstIndex(where: { $0.range == step.range }) {
                step.title = joined(item(at: index, in: block.lines))
            }
            step.section.length = max(0, min(step.section.upperBound, end) - step.section.location)
            return step
        }
    }

    // MARK: - Decisions

    /// `- The question? **The answer** (you)`
    private func decisions(in lines: ArraySlice<MarkdownLine>) -> [FeaturePage.Decision] {
        lines.indices.compactMap { index in
            guard lines[index].kind.isListLike else { return nil }
            let item = item(at: index, in: lines)
            let range = MarkdownRange(lines[index].range.location..<(item.last?.range.upperBound ?? lines[index].range.upperBound))
            return decision(joinedSource(item), range: range)
        }
    }

    private func decision(_ source: String, range: MarkdownRange) -> FeaturePage.Decision? {
        let (source, maker) = splitMaker(from: source)
        let inline = Inline(source)
        var question: String?
        var answer: String
        var note: String?

        if let bold = inline.bold.first(where: { !inline.plain($0).hasSuffix("?") }) {
            question = inline.plain(MarkdownRange(0..<bold.location)).nonEmpty
            answer = inline.plain(bold)
            note = inline.plain(MarkdownRange(bold.upperBound..<inline.text.length)).trimmed(also: ".,;:-()").nonEmpty
        } else {
            // No bold answer: the question ends at its question mark.
            let whole = inline.plain(MarkdownRange(location: 0, length: inline.text.length))
            if let mark = whole.firstIndex(of: "?"), let rest = String(whole[whole.index(after: mark)...]).trimmed().nonEmpty {
                question = String(whole[...mark])
                answer = rest
            } else {
                answer = whole
            }
        }
        guard !answer.isEmpty else { return nil }
        return FeaturePage.Decision(question: question, answer: answer, note: note, maker: maker, range: range)
    }

    /// Takes "(you)" or "(Claude)" off the end.
    private func splitMaker(from source: String) -> (String, FeaturePage.Decision.Maker?) {
        var rest = source.trimmed(also: ".")
        guard rest.hasSuffix(")"), let open = rest.lastIndex(of: "(") else { return (source, nil) }
        let name = rest[rest.index(after: open)...].dropLast().lowercased()
        let maker: FeaturePage.Decision.Maker
        switch name {
        case "you", "user", "the user": maker = .user
        case "claude": maker = .claude
        default: return (source, nil)
        }
        rest = String(rest[..<open]).trimmed()
        return (rest, maker)
    }

    // MARK: - Approach

    private func approach(in lines: ArraySlice<MarkdownLine>) -> FeaturePage.Approach? {
        // Only the first table. A slice keeps the document's own indices.
        let start = lines.firstIndex { $0.kind == .tableHeader } ?? lines.endIndex
        let table: ArraySlice<MarkdownLine> = lines[start...].prefix { $0.kind.isTable && ($0.kind != .tableHeader || $0 == lines[start]) }

        var options: [FeaturePage.Option] = []
        var criteria: [String] = []
        for line in table {
            let cells = cells(of: line)
            switch line.kind {
            case .tableHeader:
                options = cells.dropFirst().map { FeaturePage.Option(name: plain($0), range: $0, cells: []) }
            case .tableRow:
                criteria.append(cells.first.map(plain) ?? "")
                for index in options.indices {
                    // A short row leaves the last options without a cell of their own.
                    let range = index + 1 < cells.count ? cells[index + 1] : MarkdownRange(location: line.range.upperBound, length: 0)
                    options[index].cells.append(cell(plain(range), range: range))
                }
            default:
                break
            }
        }

        let before = lines[..<start]
        let after = lines[table.endIndex...]
        let (question, rest) = splitQuestion(joinedSource(before))
        let note = [rest, joined(after)].compactMap { $0.nonEmpty }.joined(separator: " ").nonEmpty
        guard question != nil || note != nil || !options.isEmpty else { return nil }
        return FeaturePage.Approach(question: question, note: note, criteria: criteria, options: options, pick: nil)
    }

    private func splitQuestion(_ source: String) -> (question: String?, rest: String) {
        let inline = Inline(source)
        let whole = inline.plain(MarkdownRange(location: 0, length: inline.text.length))
        guard let mark = whole.firstIndex(of: "?") else { return (nil, whole) }
        return (String(whole[...mark]).nonEmpty, String(whole[whole.index(after: mark)...]).trimmed())
    }

    private static let crosses: Set<Character> = ["✗", "✘", "❌", "✕", "✖", "❎"]

    /// A cross at either end of the cell rules its option out.
    private func cell(_ source: String, range: MarkdownRange) -> FeaturePage.Cell {
        // Some crosses are followed by a mark that asks for the emoji form.
        let isCross: (Character) -> Bool = { character in
            Self.crosses.contains(character) || character.unicodeScalars.first.map { Self.crosses.contains(Character($0)) } == true
        }
        var words = Substring(source)
        var rulesOut = false
        while let first = words.first, isCross(first) || first == " " {
            rulesOut = rulesOut || isCross(first)
            words.removeFirst()
        }
        while let last = words.last, isCross(last) || last == " " {
            rulesOut = rulesOut || isCross(last)
            words.removeLast()
        }
        return FeaturePage.Cell(text: String(words), rulesOut: rulesOut, range: range)
    }

    /// The cells of a table line, without their padding. `\|` doesn't end a cell.
    private func cells(of line: MarkdownLine) -> [MarkdownRange] {
        var ranges: [MarkdownRange] = []
        var start = line.range.location
        for index in line.range.range where text[index] == Unit.pipe {
            if index > line.range.location, text[index - 1] == Unit.backslash { continue }
            ranges.append(MarkdownRange(start..<index))
            start = index + 1
        }
        ranges.append(MarkdownRange(start..<line.range.upperBound))
        ranges = ranges.map(withoutPadding)
        // The pipes at the edges of the line are optional and hold no cell. An empty first cell
        // after an edge pipe is a real one: the corner of the table.
        let source = withoutPadding(line.range)
        if text.unit(at: source.location) == Unit.pipe { ranges.removeFirst() }
        if ranges.count > 1, text.unit(at: source.upperBound - 1) == Unit.pipe, text.unit(at: source.upperBound - 2) != Unit.backslash { ranges.removeLast() }
        return ranges
    }

    private func withoutPadding(_ range: MarkdownRange) -> MarkdownRange {
        var start = range.location
        var end = range.upperBound
        while start < end, Unit.isWhitespace(text[start]) { start += 1 }
        while end > start, Unit.isWhitespace(text[end - 1]) { end -= 1 }
        return MarkdownRange(start..<end)
    }

    private static let pickWords: Set<String> = ["picked", "chosen", "your pick", "my pick", "pick", "selected"]

    /// Which option won, from the strongest sign the page gives to the weakest.
    private func pick(in approach: FeaturePage.Approach, decisions: [FeaturePage.Decision]) -> Int? {
        let options = approach.options
        let said = options.indices.filter { index in
            pickLabel(in: options[index].name) != nil
                || options[index].cells.contains { Self.pickWords.contains($0.text.lowercased()) }
        }
        if said.count == 1 { return said[0] }

        let answers = decisions.filter { $0.question != nil && $0.question == approach.question }.map { $0.answer.lowercased() }
        let decided = options.indices.filter { index in
            let name = shortName(options[index].name)
            return name.count > 2 && answers.contains { $0.contains(name) || name.contains($0) }
        }
        if decided.count == 1 { return decided[0] }

        let left = options.indices.filter { !options[$0].isRuledOut }
        return left.count == 1 && options.count > 1 ? left[0] : nil
    }

    /// The "(chosen)" at the end of an option's name.
    private func pickLabel(in name: String) -> String? {
        guard name.hasSuffix(")"), let open = name.lastIndex(of: "(") else { return nil }
        let label = name[name.index(after: open)...].dropLast().lowercased()
        return Self.pickWords.contains(label) ? String(name[open...]) : nil
    }

    /// "JSON data" for "B: JSON data (chosen)"
    private func shortName(_ name: String) -> String {
        var short = name
        if let label = pickLabel(in: name) { short = String(name.dropLast(label.count)).trimmed() }
        if let colon = short.firstIndex(of: ":"), short.distance(from: short.startIndex, to: colon) <= 2 {
            short = String(short[short.index(after: colon)...]).trimmed()
        }
        return short.lowercased()
    }

    // MARK: - Text

    private func item(at index: Int, in lines: ArraySlice<MarkdownLine>) -> ArraySlice<MarkdownLine> {
        let rest: ArraySlice<MarkdownLine> = lines[(index + 1)...].prefix(while: \.isContinuation)
        return lines[index..<rest.endIndex]
    }

    /// Hard-wrapped lines as one, with their Markdown.
    private func joinedSource(_ lines: ArraySlice<MarkdownLine>) -> String {
        lines.compactMap { text.string(in: withoutPadding($0.contentRange)).nonEmpty }.joined(separator: " ")
    }

    private func joined(_ lines: ArraySlice<MarkdownLine>) -> String {
        let inline = Inline(joinedSource(lines))
        return inline.plain(MarkdownRange(location: 0, length: inline.text.length))
    }

    private func plain(_ range: MarkdownRange) -> String {
        let inline = Inline(text.string(in: range))
        return inline.plain(MarkdownRange(location: 0, length: inline.text.length))
    }
}

/// A line's words without the Markdown around them. Unlike `OutlineHeading.cleanTitle`, it keeps
/// characters such as the underscore in `print_letter`.
private struct Inline {
    let text: MarkdownText
    let bold: [MarkdownRange]
    private let hidden: [MarkdownRange]

    init(_ source: String) {
        text = MarkdownText(source)
        var spans: [MarkdownSpan] = []
        InlineParser.parse(text, range: MarkdownRange(location: 0, length: text.length), into: &spans)
        bold = spans.filter { $0.kind == .strong }.map(\.range).sorted { $0.location < $1.location }
        hidden = spans.filter {
            switch $0.kind {
            case .syntax, .linkDestination: true
            default: false
            }
        }.map(\.range)
    }

    func plain(_ range: MarkdownRange) -> String {
        let units = range.range.filter { index in !hidden.contains { $0.contains(index) } }.map { text[$0] }
        return String(decoding: units, as: UTF16.self).trimmed()
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }

    func trimmed(also extra: String = "") -> String {
        let isEdge: (Character) -> Bool = { $0.isWhitespace || extra.contains($0) }
        var slice = Substring(self)
        while let first = slice.first, isEdge(first) { slice.removeFirst() }
        while let last = slice.last, isEdge(last) { slice.removeLast() }
        return String(slice)
    }
}
