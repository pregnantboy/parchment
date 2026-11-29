import CryptoKit
import Foundation
import Observation

/// Copies of a document taken just before each change Claude (or another app) makes to it, so any
/// of them can be looked at again or restored. Kept on this Mac only, in
/// `~/Library/Application Support/Parchment/History/<file>/`: the newest 200 per document, none
/// older than 30 days.
@Observable
final class SnapshotStore {
    struct Snapshot: Codable, Identifiable, Hashable {
        var id: String
        /// Seconds since 1970.
        var date: Double
        /// What came next, read after "Before": "Claude Code’s edit", "a change on disk".
        var label: String
        var length: Int
    }

    private(set) var snapshots: [Snapshot] = []

    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var lastText: String?

    static let maximumCount = 200
    static let maximumAge: TimeInterval = 30 * 24 * 60 * 60

    /// Points the store at a document's file, loading its history.
    func setFileURL(_ url: URL?) {
        let newFolder = url.map(Self.folder(for:))
        guard newFolder != folder else { return }
        folder = newFolder
        lastText = nil
        snapshots = newFolder.flatMap(Self.loadIndex) ?? []
    }

    /// Keeps a copy of `text` as it was before a change. Skips a copy identical to the last one.
    func record(_ text: String, label: String) {
        guard let folder, text != lastText else { return }
        if lastText == nil, let newest = snapshots.last, let saved = self.text(of: newest), saved == text { return }
        lastText = text
        let now = Date().timeIntervalSince1970
        let snapshot = Snapshot(id: String(format: "%.3f", now).replacingOccurrences(of: ".", with: "-"), date: now, label: label, length: text.utf16.count)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: folder.appendingPathComponent(snapshot.id + ".md"), options: .atomic)
        } catch {
            return
        }
        snapshots.append(snapshot)
        prune(now: now)
        saveIndex()
    }

    func text(of snapshot: Snapshot) -> String? {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(snapshot.id + ".md")) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Private

    private static func folder(for url: URL) -> URL {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let digest = SHA256.hash(data: Data(path.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let name = url.deletingPathExtension().lastPathComponent.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(32)
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Parchment/History", isDirectory: true)
            .appendingPathComponent("\(name)-\(digest)", isDirectory: true)
    }

    private static func loadIndex(_ folder: URL) -> [Snapshot]? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("index.json")) else { return nil }
        return try? JSONDecoder().decode([Snapshot].self, from: data)
    }

    private func saveIndex() {
        guard let folder, let data = try? JSONEncoder().encode(snapshots) else { return }
        try? data.write(to: folder.appendingPathComponent("index.json"), options: .atomic)
    }

    private func prune(now: Double) {
        let cutoff = now - Self.maximumAge
        var removed = snapshots.filter { $0.date < cutoff }
        snapshots.removeAll { $0.date < cutoff }
        if snapshots.count > Self.maximumCount {
            removed += snapshots.prefix(snapshots.count - Self.maximumCount)
            snapshots.removeFirst(snapshots.count - Self.maximumCount)
        }
        guard let folder else { return }
        for snapshot in removed {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(snapshot.id + ".md"))
        }
    }
}
