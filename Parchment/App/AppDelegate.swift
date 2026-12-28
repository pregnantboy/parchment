import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // One window, so no tab bar or tab items in its menus.
        NSWindow.allowsAutomaticWindowTabbing = false
        ClaudeConnection.shared.start()
    }

    /// Without this, an app with a single window quits when that window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
