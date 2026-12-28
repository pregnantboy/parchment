import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Before the window shows, so it doesn't start out in the other look.
    func applicationWillFinishLaunching(_ notification: Notification) {
        Appearance.saved.apply()
    }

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
