import SwiftUI

@main
struct ParchmentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // With iCloud Drive on, document apps open the Open panel at launch. Turning this
        // AppKit default off makes Parchment start on a blank page instead. Windows macOS
        // restores from last time still come back as usual.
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

        // Second, so Parchment still starts on a document. It adds Window > Plans.
        Window("Plans", id: PlansWindow.id) {
            PlansWindow()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1080, height: 760)
        .keyboardShortcut("p", modifiers: [.command, .option])

        Settings {
            SettingsView()
        }
    }
}
