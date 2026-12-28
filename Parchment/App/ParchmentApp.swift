import SwiftUI

@main
struct ParchmentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var model = PlansModel()

    var body: some Scene {
        // The whole app is this window, with its settings beside it. A click on the Dock icon brings it back.
        Window("Plans", id: PlansWindow.id) {
            PlansWindow(model: model)
        }
        .defaultLaunchBehavior(.presented)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1080, height: 760)
        .keyboardShortcut("p", modifiers: [.command, .option])
        .commands {
            ClaudeCommands()
        }

        Settings {
            SettingsWindow(model: model)
        }
        .windowStyle(.hiddenTitleBar)
    }
}

/// Parchment > Connect to Claude Code, or Disconnect.
private struct ClaudeCommands: Commands {
    private let connection = ClaudeConnection.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if !connection.isConnected {
                Button("Connect to Claude Code\u{2026}", action: { ask { connection.confirmConnect() } })
            }
            if connection.isConnected || connection.hasOldHook {
                Button("Disconnect from Claude Code\u{2026}", action: { ask { connection.confirmDisconnect() } })
            }
        }
    }

    /// The question shows on the window, which may be closed.
    private func ask(_ question: () -> Void) {
        openWindow(id: PlansWindow.id)
        question()
    }
}
