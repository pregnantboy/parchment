import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AgentMonitor.shared.start()
        BridgeServer.shared.start()
        Updater.shared.start()
        LicenseManager.shared.refresh()
        if LicenseManager.shared.status == .expired {
            remindTrialEnded()
        }
    }

    /// Once per launch after the trial: buy, enter a key in Settings, or carry on for now.
    private func remindTrialEnded() {
        let alert = NSAlert()
        alert.messageText = "Your Parchment trial has ended"
        alert.informativeText = "Thanks for trying Parchment. Buy a license to keep using it, or enter the key you bought in Settings."
        if LicenseManager.shared.storeURL != nil {
            alert.addButton(withTitle: "Buy Parchment\u{2026}")
        }
        alert.addButton(withTitle: "Enter Key\u{2026}")
        alert.addButton(withTitle: "Not Now")
        let response = alert.runModal()
        let hasBuy = LicenseManager.shared.storeURL != nil
        if hasBuy, response == .alertFirstButtonReturn {
            LicenseManager.shared.buy()
        } else if response == (hasBuy ? .alertSecondButtonReturn : .alertFirstButtonReturn) {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
    }
}
