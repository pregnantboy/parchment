/// The lines of a plan the user can point at: a step, an option, or one cell of the comparison.
extension FeaturePage {
    public enum Line: Hashable, Sendable {
        case step(Int)
        case option(Int)
        case cell(option: Int, criterion: Int)
    }

    /// The words on a line, or nil when the page has no such line.
    public func text(of line: Line) -> String? {
        switch line {
        case .step(let index):
            return steps.indices.contains(index) ? steps[index].title : nil
        case .option(let index):
            return option(index)?.name
        case .cell(let index, let criterion):
            guard let cells = option(index)?.cells, cells.indices.contains(criterion) else { return nil }
            return cells[criterion].text
        }
    }

    /// True until the first step is started: this is when the user compares the options, comments
    /// and approves.
    public var isUnderReview: Bool {
        !steps.isEmpty && steps.allSatisfy { ($0.taskState ?? .open) == .open }
    }

    /// The number each step goes by, counting only the outermost ones. A sub-step has none.
    public var stepNumbers: [Int?] {
        let outermost = steps.map(\.indent).min() ?? 0
        var count = 0
        return steps.map { step in
            guard step.indent == outermost else { return nil }
            count += 1
            return count
        }
    }

    /// The number of the step at `index`, or of the step it is a part of.
    public func number(ofStep index: Int) -> Int? {
        stepNumbers.prefix(index + 1).last { $0 != nil } ?? nil
    }

    /// The lines whose words are new or different from `old`. Ticking a step or moving it doesn't
    /// count, only its words do.
    public func linesChanged(since old: FeaturePage) -> Set<Line> {
        var changed: Set<Line> = []

        // Counted, so a second step with the same words as an old one still shows as new.
        var known: [String: Int] = [:]
        for step in old.steps { known[step.title, default: 0] += 1 }
        for (index, step) in steps.enumerated() {
            if let left = known[step.title], left > 0 {
                known[step.title] = left - 1
            } else {
                changed.insert(.step(index))
            }
        }

        guard let approach else { return changed }
        let oldOptions = old.approach?.options ?? []
        for (index, option) in approach.options.enumerated() {
            // A renamed option is compared with the one that stood in its place.
            let sameName = oldOptions.firstIndex { $0.name == option.name }
            if sameName == nil || (approach.pick == index) != (old.approach?.pick == sameName) {
                changed.insert(.option(index))
            }
            guard let place = sameName ?? (oldOptions.indices.contains(index) ? index : nil) else { continue }
            for (criterion, cell) in option.cells.enumerated() {
                let row = old.approach?.criteria.firstIndex(of: approach.criteria[criterion])
                let before = row.flatMap { oldOptions[place].cells.indices.contains($0) ? oldOptions[place].cells[$0] : nil }
                if before?.text != cell.text || before?.rulesOut != cell.rulesOut {
                    changed.insert(.cell(option: index, criterion: criterion))
                }
            }
        }
        return changed
    }

    private func option(_ index: Int) -> Option? {
        guard let options = approach?.options, options.indices.contains(index) else { return nil }
        return options[index]
    }
}

// MARK: - Durations

extension FeaturePage.Approach {
    /// How long each option takes next to the longest one, from 0 to 1, for a row that compares
    /// durations ("2 days", "3 hours"). Nil when any cell in the row is something else.
    public func durations(for criterion: Int) -> [Double]? {
        guard options.count > 1 else { return nil }
        var hours: [Double] = []
        for option in options {
            guard option.cells.indices.contains(criterion),
                  let length = Self.hours(in: option.cells[criterion].text) else { return nil }
            hours.append(length)
        }
        guard let longest = hours.max(), longest > 0 else { return nil }
        return hours.map { $0 / longest }
    }

    private static let units: [String: Double] = [
        "minute": 1.0 / 60, "min": 1.0 / 60, "hour": 1, "hr": 1, "day": 8, "week": 40, "month": 160
    ]
    private static let numbers: [String: Double] = [
        "half": 0.5, "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10
    ]
    private static let openers: Set<String> = ["about", "around", "roughly", "under", "over", "up", "to"]

    /// Working hours in "2 days", "About an hour", "1–2 weeks" (the larger one) or "half a day".
    static func hours(in text: String) -> Double? {
        var amount: Double?
        for word in words(in: text.lowercased()) {
            if let number = Double(word) ?? numbers[word] {
                // "half a day" stays a half, and "1 to 2 days" ends as two.
                if amount == nil || !["a", "an"].contains(word) { amount = number }
            } else if let unit = units[word] ?? (word.last == "s" ? units[String(word.dropLast())] : nil) {
                return amount.map { $0 * unit }
            } else if !openers.contains(word) {
                return nil
            }
        }
        return nil
    }

    /// Splits between letters and digits too, so "3h" and "2–3 days" come apart.
    private static func words(in text: String) -> [String] {
        var words: [String] = []
        var word = ""
        for character in text {
            let joins = character.isLetter || character.isNumber || (character == "." && word.last?.isNumber == true)
            if !joins || (word.last.map { $0.isLetter != character.isLetter } ?? false) {
                if !word.isEmpty { words.append(word) }
                word = ""
            }
            if joins { word.append(character) }
        }
        if !word.isEmpty { words.append(word) }
        return words
    }
}
