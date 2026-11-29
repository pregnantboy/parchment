import SwiftUI

struct ParchmentCommands: Commands {
    @FocusedValue(\.editorController) private var editor
    @AppStorage(PreferenceKey.fontSize) private var fontSize = EditorMetrics.defaultFontSize
    @AppStorage(PreferenceKey.focusMode) private var isFocusMode = false
    @AppStorage(PreferenceKey.typewriterMode) private var isTypewriterMode = false
    @AppStorage(PreferenceKey.followClaude) private var followsClaude = true

    @AppStorage(PreferenceKey.showsOutlineSidebar) private var showsOutlineSidebar = true
    @AppStorage(PreferenceKey.showsComments) private var showsComments = false

    private var isReading: Binding<Bool> {
        Binding(
            get: { editor?.isReading ?? false },
            set: { editor?.isReading = $0 }
        )
    }

    private var outlineTitle: String {
        if editor?.isOutlineSidebarAvailable == true, showsOutlineSidebar {
            return "Hide Outline"
        }
        return "Show Outline"
    }

    var body: some Commands {
        CommandMenu("Format") {
            Group {
            Button("Bold") { editor?.perform(.bold) }
                .keyboardShortcut("b", modifiers: .command)
            Button("Italic") { editor?.perform(.italic) }
                .keyboardShortcut("i", modifiers: .command)
            Button("Strikethrough") { editor?.perform(.strikethrough) }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Inline Code") { editor?.perform(.inlineCode) }
                .keyboardShortcut("c", modifiers: [.command, .option])
            Button("Link") { editor?.perform(.link) }
                .keyboardShortcut("k", modifiers: .command)

            Divider()

            Menu("Heading") {
                Button("Body") { editor?.perform(.heading(0)) }
                    .keyboardShortcut("0", modifiers: .command)
                Button("Heading 1") { editor?.perform(.heading(1)) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Heading 2") { editor?.perform(.heading(2)) }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Heading 3") { editor?.perform(.heading(3)) }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Heading 4") { editor?.perform(.heading(4)) }
                    .keyboardShortcut("4", modifiers: .command)
                Button("Heading 5") { editor?.perform(.heading(5)) }
                    .keyboardShortcut("5", modifiers: .command)
                Button("Heading 6") { editor?.perform(.heading(6)) }
                    .keyboardShortcut("6", modifiers: .command)
            }

            Divider()

            Button("Toggle Task") { editor?.perform(.task) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Indent") { editor?.perform(.indent) }
                .keyboardShortcut("]", modifiers: .command)
            Button("Outdent") { editor?.perform(.outdent) }
                .keyboardShortcut("[", modifiers: .command)
            }
            .disabled(editor == nil || editor?.isReading == true)
        }

        CommandGroup(after: .appInfo) {
            Button("Check for Updates\u{2026}") { Updater.shared.checkForUpdates() }
                .disabled(!Updater.shared.isConfigured)
        }

        CommandGroup(after: .importExport) {
            Button("Export as HTML\u{2026}") {
                if let editor { Exporter.export(editor, as: .html) }
            }
            .disabled(editor == nil)
            Button("Export as PDF\u{2026}") {
                if let editor { Exporter.export(editor, as: .pdf) }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(editor == nil)
        }

        CommandMenu("Review") {
            Button("Add Comment") { editor?.beginDraft(.comment) }
                .keyboardShortcut("m", modifiers: [.command, .option])
                .disabled(editor == nil)
            Button("Suggest Edit") { editor?.beginDraft(.suggestion) }
                .keyboardShortcut("m", modifiers: [.command, .option, .shift])
                .disabled(editor == nil || editor?.isReading == true)
            Divider()
            Toggle("Show Comments", isOn: $showsComments)
                .keyboardShortcut("c", modifiers: [.command, .option, .shift])
            Button("Copy Prompt for Claude") { editor?.copyPromptForClaude() }
                .disabled(editor == nil)
            Divider()
            Button("Earlier Versions\u{2026}") { editor?.isShowingHistory = true }
                .keyboardShortcut("y", modifiers: [.command, .option])
                .disabled(editor == nil)
        }

        CommandGroup(after: .toolbar) {
            Toggle("Reading Mode", isOn: isReading)
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(editor == nil)
            Toggle("Focus Mode", isOn: $isFocusMode)
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Toggle("Typewriter Mode", isOn: $isTypewriterMode)
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Button(outlineTitle) { editor?.toggleOutline() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(editor == nil)

            Divider()

            Toggle("Follow Claude", isOn: $followsClaude)
            Button("Show Claude\u{2019}s Activity") { editor?.isShowingAgentActivity.toggle() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(editor?.isFollowedByClaude != true)
            Button("Stop Following Claude") { editor?.stopFollowingClaude() }
                .disabled(editor?.isFollowedByClaude != true)

            Divider()

            Button("Bigger") { fontSize = min(fontSize + 1, EditorMetrics.fontSizeRange.upperBound) }
                .keyboardShortcut("+", modifiers: .command)
            // ⌘= without Shift, as in other Mac apps; hidden so the menu shows one Bigger item.
            Button("Bigger") { fontSize = min(fontSize + 1, EditorMetrics.fontSizeRange.upperBound) }
                .keyboardShortcut("=", modifiers: .command)
                .hidden()
            Button("Smaller") { fontSize = max(fontSize - 1, EditorMetrics.fontSizeRange.lowerBound) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Actual Size") { fontSize = EditorMetrics.defaultFontSize }
                .keyboardShortcut("0", modifiers: [.command, .option])
        }
    }
}
