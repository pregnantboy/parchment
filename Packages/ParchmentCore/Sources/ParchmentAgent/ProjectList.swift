import Foundation

/// How the user arranged their projects: names of their own, an order, and which are hidden.
/// It's kept by folder name and never touches the folders, since Claude Code finds a project's
/// pages by that name.
public struct ProjectList: Sendable, Equatable {
    private struct Saved: Codable, Equatable {
        var names: [String: String] = [:]
        var order: [String] = []
        var hidden: Set<String> = []

        init() {}

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            names = try values.decodeIfPresent([String: String].self, forKey: .names) ?? [:]
            order = try values.decodeIfPresent([String].self, forKey: .order) ?? []
            hidden = try values.decodeIfPresent(Set<String>.self, forKey: .hidden) ?? []
        }
    }

    private let file: URL
    private var saved: Saved

    public static func file(home: URL) -> URL {
        ClaudePlugin.supportFolder(home: home).appendingPathComponent("projects.json")
    }

    public init(file: URL) {
        self.file = file
        saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    public func name(of project: PageLibrary.Project) -> String {
        name(ofFolder: project.id)
    }

    public func name(ofFolder folder: String) -> String {
        saved.names[folder] ?? PageLibrary.Project.name(ofFolder: folder)
    }

    public func isHidden(_ folder: String) -> Bool {
        saved.hidden.contains(folder)
    }

    /// In the user's order. Projects they never placed come after, by name.
    public func arranged(_ projects: [PageLibrary.Project]) -> [PageLibrary.Project] {
        let places = Dictionary(saved.order.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        return projects.sorted { a, b in
            switch (places[a.id], places[b.id]) {
            case (let a?, let b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil):
                let order = name(of: a).localizedStandardCompare(name(of: b))
                return order == .orderedSame ? a.id < b.id : order == .orderedAscending
            }
        }
    }

    // MARK: Changing it

    /// No name, or the folder's own, goes back to the folder's name.
    public mutating func rename(_ folder: String, to name: String) throws {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        saved.names[folder] = name.isEmpty || name == PageLibrary.Project.name(ofFolder: folder) ? nil : name
        try save()
    }

    public mutating func setHidden(_ isHidden: Bool, _ folder: String) throws {
        if isHidden { saved.hidden.insert(folder) } else { saved.hidden.remove(folder) }
        try save()
    }

    /// Projects that aren't here now keep their place after these.
    public mutating func arrange(_ folders: [String]) throws {
        var seen: Set<String> = []
        saved.order = (folders + saved.order).filter { seen.insert($0).inserted }
        try save()
    }

    /// For a project whose pages went to the Trash. Its name and place stay, for when it's put
    /// back, but a new one in the same folder must not start out hidden.
    public mutating func removed(_ folder: String) throws {
        try setHidden(false, folder)
    }

    private func save() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(saved).write(to: file, options: .atomic)
    }
}
