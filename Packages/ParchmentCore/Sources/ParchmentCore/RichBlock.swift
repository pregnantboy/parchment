/// A fenced code block Parchment draws as a picture: a Mermaid diagram, a LaTeX formula, a CSV grid
/// or a chart. The file keeps the plain fence, so it still reads in any other editor.
public struct RichBlock: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable, CaseIterable {
        case mermaid
        case latex
        case csv
        case chart

        public init?(language: String) {
            switch language {
            case "mermaid": self = .mermaid
            case "latex", "tex", "math": self = .latex
            case "csv": self = .csv
            case "chart": self = .chart
            default: return nil
            }
        }
    }

    public var kind: Kind
    /// The lines between the fences.
    public var source: String
    /// Index of the opening fence line and of the closing one (the last line when unclosed).
    public var lines: ClosedRange<Int>
    /// The whole block, fences included, without the closing fence's line break.
    public var range: MarkdownRange

    /// Every rich block in a parsed document. Unclosed fences are skipped: the block is still being typed.
    public static func blocks(in lines: [MarkdownLine], text: MarkdownText) -> [RichBlock] {
        var blocks: [RichBlock] = []
        var index = 0
        while index < lines.count {
            guard case .fence(let language, true) = lines[index].kind, let kind = Kind(language: language) else {
                index += 1
                continue
            }
            var end = index + 1
            var closed = false
            while end < lines.count {
                if case .fence(_, false) = lines[end].kind {
                    closed = true
                    break
                }
                guard lines[end].kind.isCodeBlock else { break }
                end += 1
            }
            guard closed else {
                index = end
                continue
            }
            let bodyLines = lines[(index + 1)..<end]
            let source = bodyLines.map { text.string(in: $0.range) }.joined(separator: "\n")
            let start = lines[index].range.location
            blocks.append(RichBlock(
                kind: kind,
                source: source,
                lines: index...end,
                range: MarkdownRange(location: start, length: lines[end].range.upperBound - start)
            ))
            index = end + 1
        }
        return blocks
    }
}

/// Comma-separated values, read the usual way: quoted fields may hold commas, quotes ("") and line breaks.
public enum CSV {
    public static func rows(_ source: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var characters = Array(source)
        if characters.last != "\n" { characters.append("\n") }
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"" where field.isEmpty:
                    inQuotes = true
                case ",":
                    row.append(field)
                    field = ""
                case "\n", "\r\n":
                    row.append(field)
                    field = ""
                    if !(row.count == 1 && row[0].isEmpty) {
                        rows.append(row)
                    }
                    row = []
                case "\r":
                    break
                default:
                    field.append(character)
                }
            }
            index += 1
        }
        return rows.map { $0.map(trimmed) }
    }

    private static func trimmed(_ field: String) -> String {
        var scalars = Substring(field)
        while let first = scalars.first, first == " " || first == "\t" { scalars.removeFirst() }
        while let last = scalars.last, last == " " || last == "\t" { scalars.removeLast() }
        return String(scalars)
    }
}

/// A ```chart block: an optional `type: line` or `type: bar` first line, then CSV with a header.
/// The first column holds the labels along the bottom; every other column is a series of numbers.
public struct ChartSpec: Hashable, Sendable {
    public enum Style: String, Hashable, Sendable {
        case line
        case bar
    }

    public struct Series: Hashable, Sendable {
        public var name: String
        /// One value per label; `nil` where the cell is empty or not a number.
        public var values: [Double?]
    }

    public var style: Style
    public var labelTitle: String
    public var labels: [String]
    public var series: [Series]

    public enum Failure: Error, Hashable, Sendable, CustomStringConvertible {
        case noData
        case noSeries
        case unknownType(String)

        public var description: String {
            switch self {
            case .noData: "A chart needs a header row and at least one row of data."
            case .noSeries: "A chart needs at least one column of numbers after the labels."
            case let .unknownType(type): "Unknown chart type \"\(type)\". Use line or bar."
            }
        }
    }

    public static func parse(_ source: String) -> Result<ChartSpec, Failure> {
        var body = Substring(source)
        var style = Style.bar
        if let newline = body.firstIndex(of: "\n") ?? (body.isEmpty ? nil : body.endIndex) {
            let first = body[body.startIndex..<newline]
            let lowered = first.lowercased()
            if lowered.hasPrefix("type:") {
                let value = lowered.dropFirst(5).trimmingSpaces()
                guard let parsed = Style(rawValue: value) else { return .failure(.unknownType(value)) }
                style = parsed
                body = newline < body.endIndex ? body[body.index(after: newline)...] : ""
            }
        }
        let rows = CSV.rows(String(body))
        guard rows.count >= 2, let header = rows.first, header.count >= 1 else { return .failure(.noData) }
        guard header.count >= 2 else { return .failure(.noSeries) }
        let data = rows.dropFirst()
        let series = (1..<header.count).map { column in
            Series(name: header[column], values: data.map { row in
                column < row.count ? Double(row[column].replacingCommasInNumbers()) : nil
            })
        }
        return .success(ChartSpec(style: style, labelTitle: header[0], labels: data.map { $0.first ?? "" }, series: series))
    }
}

private extension StringProtocol {
    func trimmingSpaces() -> String {
        var value = Substring(self)
        while value.first == " " { value.removeFirst() }
        while value.last == " " { value.removeLast() }
        return String(value)
    }
}

private extension String {
    /// "1 200", "1_200" → "1200": spaces and underscores used to group digits.
    func replacingCommasInNumbers() -> String {
        String(filter { $0 != " " && $0 != "_" })
    }
}
