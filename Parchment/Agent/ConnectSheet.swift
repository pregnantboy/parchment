import ParchmentAgent
import SwiftUI

/// Connecting and disconnecting, each saying what changes before changing it.
struct ConnectSheet: View {
    let sheet: ClaudeConnection.Sheet
    private let connection = ClaudeConnection.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch sheet {
            case .connect(let changes): connect(changes)
            case .connected: connected
            case .disconnect: disconnect
            case .problem(let problem):
                heading(problem.title, problem.text)
                buttons { done("OK") }
            }
        }
        .padding(28)
        .frame(width: 440, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Color.softInk)
        .font(.system(size: 13))
        .background(Color.softSurface)
        .presentationBackground(Color.softSurface)
    }

    // MARK: The four

    @ViewBuilder
    private func connect(_ changes: ClaudeConnection.Changes) -> some View {
        heading("Connect to Claude Code", "Adds one plugin. It does nothing in a conversation until you start a page there.")
        VStack(alignment: .leading, spacing: 18) {
            part("doc.text", "A plan you can read here", "Type **/parchment:start** in a conversation.")
            part("text.bubble", "Comments and approvals", "They go to Claude by themselves.")
            if changes.takesOutOldHook {
                part("minus.circle", "The old Parchment hook is taken out", "The plugin does its job.")
            }
            if !changes.turnsOff.isEmpty {
                part("minus.circle", "The test plugin is switched off", changes.turnsOff.joined(separator: ", "))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .soft(.sunk, in: .rect(cornerRadius: 18))
        .padding(.top, 22)
        Text("It goes in ~/.claude/skills/parchment. Disconnect takes it out again.")
            .font(.system(size: 12))
            .foregroundStyle(Color.softSecondary)
            .padding(.top, 14)
        buttons {
            cancel
            Button("Connect", action: connection.connect)
                .buttonStyle(SoftButtonStyle(isProminent: true, height: 34, sidePadding: 18))
                .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder
    private var connected: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(LinearGradient.softCoral, in: .circle)
            .accessibilityHidden(true)
            .padding(.bottom, 18)
        heading("Connected", "Start a page in any Claude Code conversation.")
        VStack(alignment: .leading, spacing: 18) {
            command(1, "/reload-plugins", "In a conversation that is already open")
            command(2, "/parchment:start", "Then what you want to build")
        }
        .padding(20)
        .soft(.sunk, in: .rect(cornerRadius: 18))
        .padding(.top, 22)
        buttons { done("Done") }
    }

    @ViewBuilder
    private var disconnect: some View {
        heading("Disconnect from Claude Code?", "This takes out everything Parchment added to Claude Code. Your pages and comments stay.")
        buttons {
            cancel
            Button("Disconnect", action: connection.disconnect)
                .buttonStyle(SoftButtonStyle(isProminent: true, height: 34, sidePadding: 18))
                .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Parts

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .foregroundStyle(Color.softSecondary)
                .lineSpacing(3)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func part(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(Color.softAccent)
                .frame(width: 22, height: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.medium)
                Text(LocalizedStringKey(text))
                    .foregroundStyle(Color.softSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func command(_ number: Int, _ command: String, _ text: String) -> some View {
        HStack(spacing: PlanLayout.textInset - PlanLayout.mark) {
            StepMark(state: .open, number: number)
            VStack(alignment: .leading, spacing: 3) {
                Text(command)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
                Text(text)
                    .foregroundStyle(Color.softSecondary)
            }
            Spacer(minLength: 8)
            CopyButton { connection.copy(command) } label: { Text("Copy") }
                .accessibilityLabel("Copy \(command)")
        }
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 12) {
            Spacer()
            content()
        }
        .padding(.top, 26)
    }

    private var cancel: some View {
        Button("Cancel") { connection.sheet = nil }
            .buttonStyle(SoftButtonStyle(height: 34, sidePadding: 18))
            .keyboardShortcut(.cancelAction)
    }

    private func done(_ title: String) -> some View {
        Button(title) { connection.sheet = nil }
            .buttonStyle(SoftButtonStyle(isProminent: true, height: 34, sidePadding: 18))
            .keyboardShortcut(.defaultAction)
    }
}
