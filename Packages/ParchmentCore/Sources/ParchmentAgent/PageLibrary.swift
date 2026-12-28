import Foundation
import ParchmentCore

/// The feature pages Claude keeps, one Markdown file per feature in a folder per project:
/// `~/Parchment/<project>/<feature>.md`.
public struct PageLibrary: Sendable {
    public struct Entry: Identifiable, Hashable, Sendable {
        public var id: URL { url }
        public var url: URL
        /// The name of the project's folder, or nothing for a page that isn't in one.
        public var project: String
        public var page: FeaturePage
        /// The file's own words.
        public var text: String
        /// The page's title, or its file name while it has none.
        public var name: String
    }

    public struct Project: Identifiable, Hashable, Sendable {
        /// The folder's name, or nothing for the pages that aren't in one.
        public var id: String
        public var entries: [Entry]

        static func name(ofFolder folder: String) -> String {
            folder.isEmpty ? "Parchment" : folder
        }
    }

    /// Changes whenever the file does, without reading it.
    private struct Stamp: Hashable {
        var modified: Date
        var size: Int
    }

    /// Far above any real page. A larger file is something else.
    static let largestPage = 1_000_000

    public let folder: URL
    public private(set) var entries: [Entry] = []
    private var stamps: [URL: Stamp] = [:]

    public init(folder: URL) {
        self.folder = folder
    }

    public static func folder(home: URL) -> URL {
        home.appendingPathComponent("Parchment", isDirectory: true)
    }

    public func entry(at url: URL?) -> Entry? {
        entries.first { $0.url == url }
    }

    /// Every project with a page in it, in no order of its own.
    public var projects: [Project] {
        Dictionary(grouping: entries, by: \.project).map { Project(id: $0.key, entries: $0.value) }
    }

    /// What goes to the Trash when a project does: its folder, or just the pages where there is none.
    public func files(of project: Project) -> [URL] {
        project.id.isEmpty ? project.entries.map(\.url) : [folder.appendingPathComponent(project.id, isDirectory: true)]
    }

    /// Reads the files that are new or changed since last time. Returns false when nothing was.
    @discardableResult
    public mutating func refresh() -> Bool {
        var found: [URL: (project: String, stamp: Stamp)] = [:]
        for item in contents(of: folder) {
            if item.isFolder {
                for file in contents(of: item.url) where !file.isFolder && Self.isPage(file.url) {
                    found[file.url] = (item.url.lastPathComponent, file.stamp)
                }
            } else if Self.isPage(item.url) {
                found[item.url] = ("", item.stamp)
            }
        }

        var updated: [Entry] = []
        var newStamps: [URL: Stamp] = [:]
        var changed = found.count != stamps.count
        for (url, file) in found {
            if stamps[url] == file.stamp, let entry = entry(at: url) {
                updated.append(entry)
                newStamps[url] = file.stamp
                continue
            }
            changed = true
            // A file caught halfway through a save keeps its last good version. It has no stamp,
            // so it is read again next time.
            guard file.stamp.size <= Self.largestPage,
                  let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) else {
                if let entry = entry(at: url) { updated.append(entry) }
                continue
            }
            let page = FeaturePage(text)
            let name = page.title ?? url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-", with: " ")
            updated.append(Entry(url: url, project: file.project, page: page, text: text, name: name))
            newStamps[url] = file.stamp
        }
        guard changed else { return false }

        stamps = newStamps
        updated.sort {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.url.path < $1.url.path : order == .orderedAscending
        }
        guard updated != entries else { return false }
        entries = updated
        return true
    }

    private static func isPage(_ url: URL) -> Bool {
        ["md", "markdown"].contains(url.pathExtension.lowercased())
    }

    private func contents(of folder: URL) -> [(url: URL, isFolder: Bool, stamp: Stamp)] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            let stamp = Stamp(modified: values.contentModificationDate ?? .distantPast, size: values.fileSize ?? 0)
            return (url.standardizedFileURL, values.isDirectory ?? false, stamp)
        }
    }
}
