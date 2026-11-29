import SwiftUI

/// Parchment > Settings (⌘,): text size, line spacing, decorative effects and the Claude Code connection.
struct SettingsView: View {
    @AppStorage(PreferenceKey.fontSize) private var fontSize = EditorMetrics.defaultFontSize
    @AppStorage(PreferenceKey.lineHeight) private var lineHeight = EditorMetrics.defaultLineHeight
    @AppStorage(PreferenceKey.inkEffect) private var inkEffect = true
    @AppStorage(PreferenceKey.ornaments) private var ornaments = true
    @AppStorage(PreferenceKey.claudeEditsAsSuggestions) private var claudeEditsAsSuggestions = false

    var body: some View {
        Form {
            Section("Text") {
                LabeledContent("Text size") {
                    HStack {
                        Slider(value: $fontSize, in: EditorMetrics.fontSizeRange, step: 1)
                        Text("\(Int(fontSize)) pt")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                LabeledContent("Line spacing") {
                    HStack {
                        Slider(value: $lineHeight, in: EditorMetrics.lineHeightRange, step: 0.1)
                        Text(lineHeight, format: .number.precision(.fractionLength(1)))
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                HStack {
                    Spacer()
                    Button("Restore Defaults") {
                        fontSize = EditorMetrics.defaultFontSize
                        lineHeight = EditorMetrics.defaultLineHeight
                    }
                    .disabled(fontSize == EditorMetrics.defaultFontSize && lineHeight == EditorMetrics.defaultLineHeight)
                }
            }
            Section("Effects") {
                Toggle(isOn: $inkEffect) {
                    Text("Ink bleeds as you type")
                    Text("New letters land as wet ink and settle. Off while Reduce Motion is on.")
                }
                Toggle(isOn: $ornaments) {
                    Text("Ornaments")
                    Text("Wax-seal checkboxes, filigree rules, quote marks and diamond bullets.")
                }
            }
            Section("Claude Code") {
                ClaudeConnectionRow()
            }
            Section("Claude Desktop") {
                DesktopConnectionRow()
            }
            LicenseSection()
            Section("Claude\u{2019}s edits") {
                Toggle(isOn: $claudeEditsAsSuggestions) {
                    Text("Review Claude\u{2019}s edits before they go in")
                    Text("Edits Claude makes through Parchment arrive as suggestions to accept or reject, instead of typing straight into the document.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Whether Parchment is connected to Claude Code, with a button to connect or disconnect.
private struct ClaudeConnectionRow: View {
    var body: some View {
        let isConnected = AgentMonitor.shared.isConnected
        let needsUpdate = AgentMonitor.shared.needsUpdate
        LabeledContent {
            if isConnected {
                if needsUpdate {
                    Button("Update…") { ClaudeConnection.confirmConnect(isUpdate: true) }
                }
                Button("Disconnect…") { ClaudeConnection.confirmDisconnect() }
            } else {
                Button("Connect…") { ClaudeConnection.confirmConnect() }
            }
        } label: {
            Text(isConnected ? (needsUpdate ? "Connected, update available" : "Connected") : "Not connected")
            Text(needsUpdate
                ? "Update so Claude Code can edit open documents while you type and answer your comments."
                : "Lets Parchment follow the plans Claude Code writes, and lets Claude edit open documents and answer your comments.")
        }
    }
}

/// Whether Parchment's tools are in Claude Desktop, with a button to connect or disconnect.
private struct DesktopConnectionRow: View {
    var body: some View {
        let monitor = AgentMonitor.shared
        LabeledContent {
            if monitor.isDesktopConnected {
                if monitor.desktopNeedsUpdate {
                    Button("Update…") { ClaudeConnection.confirmConnectDesktop(isUpdate: true) }
                }
                Button("Disconnect…") { ClaudeConnection.confirmDisconnectDesktop() }
            } else {
                Button("Connect…") { ClaudeConnection.confirmConnectDesktop() }
            }
        } label: {
            Text(monitor.isDesktopConnected ? (monitor.desktopNeedsUpdate ? "Connected, Parchment moved" : "Connected") : "Not connected")
            Text(monitor.desktopNeedsUpdate
                ? "Parchment is in a different place than when you connected. Update so Claude Desktop finds it."
                : "Lets Claude in the Claude Desktop app write in your documents and answer your comments.")
        }
    }
}
