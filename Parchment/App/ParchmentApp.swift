import SwiftUI

@main
struct ParchmentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // With iCloud Drive on, document apps open the Open panel at launch. Turning this
        // AppKit default off keeps it away, so only the Plans window shows.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
    }

    var body: some Scene {
        DocumentGroup(newDocument: { MarkdownDocument() }) { configuration in
            DocumentWindowView(document: configuration.document, fileURL: configuration.fileURL)
        }
        .commands {
            ParchmentCommands()
        }
        // Wide enough for the outline panel beside the text at the default text size.
        .defaultSize(width: 1180, height: 820)
        // The editor opens only when the user opens a file: not at launch, not from the Dock,
        // and not with the windows of last time.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        // What Parchment opens on, and what a click on its Dock icon brings back.
        Window("Plans", id: PlansWindow.id) {
            PlansWindow()
        }
        .defaultLaunchBehavior(.presented)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1080, height: 760)
        .keyboardShortcut("p", modifiers: [.command, .option])

        Settings {
            SettingsView()
        }
    }
}
