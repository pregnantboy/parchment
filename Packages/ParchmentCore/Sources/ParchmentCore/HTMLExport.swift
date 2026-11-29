/// Turns a Markdown document into the body of an HTML page, using Parchment's own parser so the
/// export matches what the editor shows: headings, paragraphs (hard-wrapped lines joined), nested
/// lists, the four task states, quotes, code, tables, rules, images, and inline emphasis, code,
/// strikethrough and links.
public enum HTMLExport {
    public static func body(of text: MarkdownText) -> String {
        let lines = MarkdownParser.lines(in: text)
        var writer = Writer(text: text, lines: lines)
        writer.run()
        return writer.output
    }

    /// Text safe to put between tags or in an attribute.
    public static func escape(_ string: String) -> String {
        var result = ""
        result.reserveCapacity(string.utf8.count)
        for character in string {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            default: result.append(character)
            }
        }
        return result
    }

    private struct Writer {
        let text: MarkdownText
        let lines: [MarkdownLine]
        var output = ""
        /// Open lists, innermost last: their indent and whether they are numbered.
        var lists: [(indent: Int, ordered: Bool)] = []
        var isInQuote = false
        var isInParagraph = false

        init(text: MarkdownText, lines: [MarkdownLine]) {
            self.text = text
            self.lines = lines
        }

        mutating func run() {
            var index = 0
            while index < lines.count {
                let line = lines[index]
                switch line.kind {
                case .blank:
                    closeParagraph()
                    closeLists()
                    closeQuote()
                    index += 1
                case .heading(let level):
                    closeAll()
                    output += "<h\(level)>\(inline(line.contentRange, of: line))</h\(level)>\n"
                    index += 1
                case .paragraph:
                    if line.isContinuation, isInParagraph || !lists.isEmpty || isInQuote {
                        output += "\n" + inline(line.range, of: line)
                    } else {
                        closeAll()
                        output += "<p>" + inline(line.range, of: line)
                        isInParagraph = true
                    }
                    index += 1
                case .listItem, .task:
                    closeParagraph()
                    closeQuote()
                    listItem(line)
                    index += 1
                case .quote:
                    closeParagraph()
                    closeLists()
                    if !isInQuote {
                        output += "<blockquote>\n"
                        isInQuote = true
                    }
                    output += "<p>" + inline(line.contentRange, of: line) + "</p>\n"
                    index += 1
                case .fence(let language, true):
                    closeAll()
                    index = codeBlock(from: index, language: language)
                case .fence, .code:
                    closeAll()
                    index = codeBlock(from: index, language: "")
                case .tableHeader:
                    closeAll()
                    index = table(from: index)
                case .tableDelimiter, .tableRow:
                    // A table without its header row: show it as text.
                    closeAll()
                    output += "<p>" + HTMLExport.escape(text.string(in: line.range)) + "</p>\n"
                    index += 1
                case .rule:
                    closeAll()
                    output += "<hr>\n"
                    index += 1
                case .image(let source):
                    closeAll()
                    let alt = imageAlt(line)
                    output += "<p><img src=\"\(HTMLExport.escape(source))\" alt=\"\(HTMLExport.escape(alt))\"></p>\n"
                    index += 1
                }
            }
            closeAll()
        }

        // MARK: Blocks

        private mutating func listItem(_ line: MarkdownLine) {
            guard let prefix = ListPrefix.parse(text, line: line.range) else { return }
            let indent = prefix.indent.length
            let ordered: Bool
            if case .ordered = prefix.marker { ordered = true } else { ordered = false }

            if line.isContinuation {
                output += "\n" + inline(line.range, of: line)
                return
            }
            while let last = lists.last, last.indent > indent {
                output += "</li>\n</\(last.ordered ? "ol" : "ul")>\n"
                lists.removeLast()
            }
            if let last = lists.last, last.indent == indent {
                output += "</li>\n"
                if last.ordered != ordered {
                    output += "</\(last.ordered ? "ol" : "ul")>\n"
                    lists.removeLast()
                    openList(indent: indent, ordered: ordered, prefix: prefix)
                }
            } else {
                openList(indent: indent, ordered: ordered, prefix: prefix)
            }

            let content = inline(MarkdownRange(location: prefix.contentStart, length: max(0, line.range.upperBound - prefix.contentStart)), of: line)
            if prefix.isTask {
                let state = switch prefix.taskState {
                case .open: "open"
                case .inProgress: "in-progress"
                case .blocked: "blocked"
                case .done: "done"
                }
                let checked = prefix.taskState.isDone ? " checked" : ""
                output += "<li class=\"task task-\(state)\"><input type=\"checkbox\" disabled\(checked)> \(content)"
            } else {
                output += "<li>\(content)"
            }
        }

        private mutating func openList(indent: Int, ordered: Bool, prefix: ListPrefix) {
            if ordered, case .ordered(let number, _) = prefix.marker, number != 1 {
                output += "<ol start=\"\(number)\">\n"
            } else {
                output += ordered ? "<ol>\n" : "<ul>\n"
            }
            lists.append((indent, ordered))
        }

        /// A fenced or indented code block; returns the index after it.
        private mutating func codeBlock(from start: Int, language: String) -> Int {
            var index = start
            var body: [String] = []
            let fenced: Bool
            if case .fence = lines[start].kind {
                fenced = true
                index += 1
            } else {
                fenced = false
            }
            while index < lines.count {
                let line = lines[index]
                if case .fence(_, false) = line.kind {
                    index += 1
                    break
                }
                guard case .code = line.kind else {
                    if !fenced { break }
                    break
                }
                body.append(text.string(in: line.range))
                index += 1
            }
            let code = HTMLExport.escape(body.joined(separator: "\n"))
            if let kind = RichBlock.Kind(language: language) {
                switch kind {
                case .csv:
                    output += csvTable(body.joined(separator: "\n"))
                case .mermaid:
                    output += "<pre class=\"mermaid\">\(code)</pre>\n"
                case .latex:
                    output += "<pre class=\"math\">\(code)</pre>\n"
                case .chart:
                    output += "<pre class=\"chart\"><code>\(code)</code></pre>\n"
                }
            } else {
                let attribute = language.isEmpty ? "" : " class=\"language-\(HTMLExport.escape(language))\""
                output += "<pre><code\(attribute)>\(code)</code></pre>\n"
            }
            return max(index, start + 1)
        }

        private func csvTable(_ source: String) -> String {
            let rows = CSV.rows(source)
            guard let header = rows.first else { return "" }
            var html = "<table>\n<thead><tr>" + header.map { "<th>\(HTMLExport.escape($0))</th>" }.joined() + "</tr></thead>\n<tbody>\n"
            for row in rows.dropFirst() {
                html += "<tr>" + row.map { "<td>\(HTMLExport.escape($0))</td>" }.joined() + "</tr>\n"
            }
            return html + "</tbody>\n</table>\n"
        }

        /// A pipe table; returns the index after it.
        private mutating func table(from start: Int) -> Int {
            var index = start
            var html = "<table>\n<thead><tr>"
            html += cells(of: lines[start]).map { "<th>\(inline($0, of: lines[start]))</th>" }.joined()
            html += "</tr></thead>\n<tbody>\n"
            index += 1
            if index < lines.count, lines[index].kind == .tableDelimiter {
                index += 1
            }
            while index < lines.count, lines[index].kind == .tableRow {
                let line = lines[index]
                html += "<tr>" + cells(of: line).map { "<td>\(inline($0, of: line))</td>" }.joined() + "</tr>\n"
                index += 1
            }
            output += html + "</tbody>\n</table>\n"
            return index
        }

        /// The ranges between a row's unescaped pipes, trimmed of spaces, without the outer pipes.
        private func cells(of line: MarkdownLine) -> [MarkdownRange] {
            let units = text.units
            var boundaries: [Int] = []
            var position = line.range.location
            while position < line.range.upperBound {
                if units[position] == Unit.backslash {
                    position += 2
                    continue
                }
                if units[position] == Unit.pipe { boundaries.append(position) }
                position += 1
            }
            var starts = [line.range.location] + boundaries.map { $0 + 1 }
            var ends = boundaries + [line.range.upperBound]
            func isBlank(_ start: Int, _ end: Int) -> Bool {
                (start..<end).allSatisfy { units[$0] == Unit.space || units[$0] == Unit.tab }
            }
            if let first = boundaries.first, isBlank(line.range.location, first) {
                starts.removeFirst()
                ends.removeFirst()
            }
            if let last = boundaries.last, isBlank(last + 1, line.range.upperBound), !starts.isEmpty {
                starts.removeLast()
                ends.removeLast()
            }
            return zip(starts, ends).map { start, end in
                var from = start
                var to = end
                while from < to, units[from] == Unit.space || units[from] == Unit.tab { from += 1 }
                while to > from, units[to - 1] == Unit.space || units[to - 1] == Unit.tab { to -= 1 }
                return MarkdownRange(location: from, length: to - from)
            }
        }

        private func imageAlt(_ line: MarkdownLine) -> String {
            let string = text.string(in: line.range)
            guard let open = string.firstIndex(of: "["), let close = string[open...].firstIndex(of: "]") else { return "" }
            return String(string[string.index(after: open)..<close])
        }

        // MARK: Closing

        private mutating func closeParagraph() {
            if isInParagraph {
                output += "</p>\n"
                isInParagraph = false
            }
        }

        private mutating func closeLists() {
            while let last = lists.popLast() {
                output += "</li>\n</\(last.ordered ? "ol" : "ul")>\n"
            }
        }

        private mutating func closeQuote() {
            if isInQuote {
                output += "</blockquote>\n"
                isInQuote = false
            }
        }

        private mutating func closeAll() {
            closeParagraph()
            closeLists()
            closeQuote()
        }

        // MARK: Inline

        /// The HTML for `range` of `line`: spans become tags and Markdown syntax is left out.
        private func inline(_ range: MarkdownRange, of line: MarkdownLine) -> String {
            guard range.length > 0 else { return "" }
            let spans = MarkdownParser.spans(for: line, in: text).filter { $0.range.touches(range) }
            var hidden = [Bool](repeating: false, count: range.length)
            var tagged: [(start: Int, length: Int, tag: String, close: String)] = []
            for span in spans {
                let start = max(span.range.location, range.location)
                let end = min(span.range.upperBound, range.upperBound)
                guard end > start else { continue }
                let tags: (String, String)?
                switch span.kind {
                case .syntax, .linkDestination, .listMarker, .quoteMarker, .taskBox:
                    for offset in (start - range.location)..<(end - range.location) { hidden[offset] = true }
                    tags = nil
                case .strong: tags = ("<strong>", "</strong>")
                case .emphasis: tags = ("<em>", "</em>")
                case .strikethrough: tags = ("<del>", "</del>")
                case .code: tags = ("<code>", "</code>")
                case .linkText(let destination): tags = ("<a href=\"\(HTMLExport.escape(destination))\">", "</a>")
                case .completedTask, .tableHeader, .codeToken: tags = nil
                }
                if let tags {
                    tagged.append((start, end - start, tags.0, tags.1))
                }
            }
            // Earlier and wider spans open first and close last, so the tags nest.
            tagged.sort { ($0.start, -$0.length) < ($1.start, -$1.length) }
            var opens: [Int: [String]] = [:]
            var closes: [Int: [String]] = [:]
            for item in tagged {
                opens[item.start, default: []].append(item.tag)
                closes[item.start + item.length, default: []].insert(item.close, at: 0)
            }
            var html = ""
            var plain: [UInt16] = []
            func flush() {
                guard !plain.isEmpty else { return }
                html += HTMLExport.escape(String(decoding: plain, as: UTF16.self))
                plain.removeAll()
            }
            for position in range.location...range.upperBound {
                if let list = closes[position] {
                    flush()
                    html += list.joined()
                }
                guard position < range.upperBound else { break }
                if let list = opens[position] {
                    flush()
                    html += list.joined()
                }
                if !hidden[position - range.location] {
                    plain.append(text.units[position])
                }
            }
            flush()
            return html
        }
    }
}
