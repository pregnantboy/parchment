import Foundation
import ParchmentCore

/// Something the user wrote about one line of a plan.
///
/// It remembers the line by its words, not its place in the file, because Claude adds and removes
/// lines above it. Once Claude rewrites the line, the comment has no line any more.
public struct PlanComment: Codable, Hashable, Identifiable, Sendable {
    public enum Place: Codable, Hashable, Sendable {
        case step
        case option
        case cell(option: String, criterion: String)
    }

    public var id: UUID
    public var text: String
    public var place: Place
    /// The line's words when the comment was written.
    public var quote: String

    /// Nil when the page has no such line, or there is nothing to say.
    public init?(_ text: String, on line: FeaturePage.Line, of page: FeaturePage, id: UUID = UUID()) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let quote = page.text(of: line) else { return nil }
        switch line {
        case .step: place = .step
        case .option: place = .option
        case .cell(let option, let criterion):
            guard let approach = page.approach, approach.criteria.indices.contains(criterion) else { return nil }
            place = .cell(option: approach.options[option].name, criterion: approach.criteria[criterion])
        }
        self.id = id
        self.text = text
        self.quote = quote
    }

    /// Where the comment belongs on the page now.
    public func line(in page: FeaturePage) -> FeaturePage.Line? {
        switch place {
        case .step:
            return page.steps.firstIndex { $0.title == quote }.map { .step($0) }
        case .option:
            return page.approach?.options.firstIndex { $0.name == quote }.map { .option($0) }
        case .cell(let optionName, let criterionName):
            guard let approach = page.approach,
                  let option = approach.options.firstIndex(where: { $0.name == optionName }),
                  let criterion = approach.criteria.firstIndex(of: criterionName) else { return nil }
            let line = FeaturePage.Line.cell(option: option, criterion: criterion)
            return page.text(of: line) == quote ? line : nil
        }
    }

    /// The comments as one message to paste into Claude, in the order the page shows their lines.
    public static func message(_ comments: [PlanComment], page: FeaturePage, path: String) -> String {
        let placed = comments
            .compactMap { comment in comment.line(in: page).map { (line: $0, comment: comment) } }
            .sorted { order(of: $0.line) < order(of: $1.line) }
        let lines = placed.map { "- " + $0.comment.described(in: page) }
        return """
        My comments on the plan in \(path):

        \(lines.joined(separator: "\n"))

        Take them one at a time and change the page as you go.
        """
    }

    /// The line it is about, then what it says, like `Step 3, "Send edits in batches": Why?`
    func described(in page: FeaturePage) -> String {
        let place: String? = switch line(in: page) {
        case .step(let index): page.stepNumbers[index].map { "Step \($0)" } ?? "Sub-step"
        case .option: "Option"
        case .cell(let option, let criterion): page.approach.map { "\($0.options[option].name), \($0.criteria[criterion])" }
        case nil: nil
        }
        return "\(place.map { $0 + ", " } ?? "")\"\(quote)\": \(text)"
    }

    private static func order(of line: FeaturePage.Line) -> (Int, Int, Int) {
        switch line {
        case .option(let index): (0, index, -1)
        case .cell(let option, let criterion): (0, option, criterion)
        case .step(let index): (1, index, 0)
        }
    }
}

/// Every comment not yet dealt with, kept in one JSON file so a restart doesn't lose them.
public struct CommentStore: Sendable {
    private let file: URL
    /// By the page's path.
    private var comments: [String: [PlanComment]]

    public static func file(home: URL) -> URL {
        ClaudePlugin.supportFolder(home: home).appendingPathComponent("comments.json")
    }

    public init(file: URL) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else {
            comments = [:]
            return
        }
        if let saved = try? JSONDecoder().decode([String: [PlanComment]].self, from: data) {
            comments = saved
        } else {
            // Set aside rather than written over, since it holds the user's own words.
            comments = [:]
            let aside = file.deletingPathExtension().appendingPathExtension("unreadable.json")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: file, to: aside)
        }
    }

    public subscript(page: URL) -> [PlanComment] {
        comments[page.path] ?? []
    }

    public mutating func add(_ comment: PlanComment, to page: URL) throws {
        comments[page.path, default: []].append(comment)
        try save()
    }

    public mutating func remove(_ id: PlanComment.ID, from page: URL) throws {
        comments[page.path]?.removeAll { $0.id == id }
        if comments[page.path]?.isEmpty == true { comments[page.path] = nil }
        try save()
    }

    private func save() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(comments).write(to: file, options: .atomic)
    }
}
