import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AgentMonitor.shared.start()
        BridgeServer.shared.start()
    }
}
