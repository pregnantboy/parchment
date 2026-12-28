import AppKit
import Observation
import ParchmentAgent

/// Connecting Parchment to Claude Code, which puts Parchment's plugin where Claude Code finds it.
@Observable
final class ClaudeConnection {
    static let shared = ClaudeConnection()

    private(set) var isConnected = false
    /// Whether an earlier Parchment's hook is still there. Connecting takes it out, and so does disconnecting.
    private(set) var hasOldHook = false
    /// What the app asks or says about the connection.
    var sheet: Sheet?
    /// Where that shows: on the window the user asked from.
    private var place = Place.plans

    enum Place { case plans, settings }

    var plansSheet: Sheet? {
        get { place == .plans ? sheet : nil }
        set { if place == .plans { sheet = newValue } }
    }

    var settingsSheet: Sheet? {
        get { place == .settings ? sheet : nil }
        set { if place == .settings { sheet = newValue } }
    }

    enum Sheet: Identifiable {
        case connect(Changes)
        case connected
        case disconnect
        case problem(Problem)

        /// One sheet for all of them, so going from asking to done doesn't close and open it.
        var id: Int { 0 }
    }

    /// What connecting changes besides adding the plugin.
    struct Changes {
        var takesOutOldHook: Bool
        /// Other copies of the plugin, by their names in Claude Code.
        var turnsOff: [String]
    }

    struct Problem {
        var title: String
        var text: String
    }

    @ObservationIgnored private let plugin: ClaudePlugin?

    private init() {
        plugin = Bundle.main.url(forResource: "ClaudePlugin", withExtension: nil).map {
            ClaudePlugin(source: $0.appendingPathComponent(ClaudePlugin.name), home: FileManager.default.homeDirectoryForCurrentUser)
        }
    }

    /// A newer Parchment brings its newer plugin along. It's Parchment's own folder, so it doesn't ask.
    func start() {
        if let plugin, plugin.needsUpdate { try? plugin.update() }
        refresh()
    }

    /// Looks again, since the plugin can be removed from Claude Code's side too.
    func refresh() {
        let isInstalled = plugin?.isInstalled ?? false
        if isConnected != isInstalled { isConnected = isInstalled }
        let hasHook = plugin?.hasOldHook ?? false
        if hasOldHook != hasHook { hasOldHook = hasHook }
    }

    // MARK: Asking first

    func confirmConnect(in place: Place = .plans) {
        self.place = place
        guard let plugin else { return }
        guard Self.hasPython else {
            sheet = .problem(Problem(title: "Apple\u{2019}s command line tools are missing", text: "Run xcode-select --install in Terminal, then connect again."))
            return
        }
        sheet = .connect(Changes(takesOutOldHook: plugin.hasOldHook, turnsOff: plugin.otherCopies))
    }

    func confirmDisconnect(in place: Place = .plans) {
        self.place = place
        if plugin != nil { sheet = .disconnect }
    }

    // MARK: Doing it

    func connect() {
        change("connect to", then: .connected) { try plugin?.install() }
    }

    func disconnect() {
        change("disconnect from", then: nil) { try plugin?.remove() }
    }

    func copy(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }

    private func change(_ verb: String, then next: Sheet?, _ body: () throws -> Void) {
        let title = "Parchment couldn\u{2019}t \(verb) Claude Code"
        do {
            try body()
            sheet = next
        } catch ClaudePlugin.Failure.unreadableSettings {
            sheet = .problem(Problem(title: title, text: "~/.claude/settings.json isn\u{2019}t valid JSON, so Parchment left it alone. Fix the file and try again."))
        } catch ClaudePlugin.Failure.folderTaken {
            sheet = .problem(Problem(title: title, text: "There is already something else in ~/.claude/skills/parchment. Move it away and try again."))
        } catch {
            sheet = .problem(Problem(title: title, text: error.localizedDescription))
        }
        refresh()
    }

    /// The hooks run on the Python in Apple's command line tools. Without those, calling it puts
    /// up an install dialog instead.
    private static var hasPython: Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
