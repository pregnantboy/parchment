import Foundation
import ParchmentCore

/// The feature pages Claude keeps, one Markdown file per feature in a folder per project:
/// `~/Parchment/<project>/<feature>.md`.
public struct PageLibrary: Sendable {
    public struct Entry: Identifiable, Hashable, Sendable {
        public var id: URL { url }
        public var url: URL
        /// The folder the page is in.
        public var project: String
        public var page: FeaturePage
        /// The file's own words.
        public var text: String
        /// The page's title, or its file name while it has none.
        public var name: String
    }

    public struct Project: Identifiable, Hashable, Sendable {
        public var id: String { name }
        public var name: String
        public var entries: [Entry]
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

    /// Projects by name, each with its unfinished features by name.
    public var projects: [Project] {
        Dictionary(grouping: entries.filter { $0.page.status != .finished }, by: \.project)
            .map { Project(name: $0.key, entries: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public var finished: [Entry] {
        entries.filter { $0.page.status == .finished }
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
                found[item.url] = (folder.lastPathComponent, item.stamp)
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
