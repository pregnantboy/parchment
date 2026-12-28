import ParchmentAgent
import SwiftUI

/// Parchment > Settings: the connection, light or dark, and the projects, all on one page.
struct SettingsWindow: View {
    let model: PlansModel

    @Bindable private var connection = ClaudeConnection.shared
    @AppStorage(PreferenceKey.appearance) private var appearance = Appearance.mac
    /// The project whose name is being typed.
    @State private var renaming: String?
    @State private var removing: PageLibrary.Project?
    /// The title bar's height. The page starts under it, on the line its buttons are on.
    @State private var titleBar = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Settings")
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: PlanLayout.barHeight)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 32) {
                claude
                look
            }
            .padding(EdgeInsets(top: 12, leading: PlanLayout.sidePadding, bottom: 32, trailing: PlanLayout.sidePadding))
            ProjectsSettings(model: model, renaming: $renaming, removing: $removing)
                // The tray's edge sits under the close button, and its rows start where the titles do.
                .padding(.horizontal, PlanLayout.windowButtonsLeading)
                .padding(.bottom, PlanLayout.windowButtonsLeading)
        }
        .frame(width: 540)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, -titleBar)
        .onGeometryChange(for: Double.self) { proxy in
            Double(proxy.safeAreaInsets.top)
        } action: { newHeight in
            titleBar = newHeight
        }
        .background {
            // A click beside a name being typed is done with it.
            Color.softSurface
                .ignoresSafeArea()
                .onTapGesture { renaming = nil }
        }
        .background { WindowButtons() }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .foregroundStyle(Color.softInk)
        .font(.system(size: 13))
        .tint(Color.softAccent)
        .sheet(item: $connection.settingsSheet) { sheet in
            ConnectSheet(sheet: sheet)
        }
        .sheet(item: $removing) { project in
            RemoveProjectSheet(model: model, project: project) { removing = nil }
        }
        .task { await model.watch() }
    }

    private var claude: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                title("Claude Code")
                HStack(spacing: 7) {
                    Circle()
                        .fill(connection.isConnected ? AnyShapeStyle(LinearGradient.softCoral) : AnyShapeStyle(Color.softFaint))
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(connection.isConnected ? "Connected" : "Not connected")
                        .foregroundStyle(Color.softSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if connection.isConnected {
                Button("Disconnect\u{2026}") { connection.confirmDisconnect(in: .settings) }
                    .buttonStyle(SoftButtonStyle.sheet)
            } else {
                Button("Connect\u{2026}") { connection.confirmConnect(in: .settings) }
                    .buttonStyle(SoftButtonStyle.sheetProminent)
            }
        }
    }

    private var look: some View {
        HStack(alignment: .top, spacing: 14) {
            title("Appearance")
                .padding(.top, AppearanceChoice.ring)
            Spacer()
            ForEach(Appearance.allCases) { choice in
                AppearanceChoice(choice: choice, isPicked: choice == appearance) {
                    appearance = choice
                    choice.apply()
                }
            }
        }
        // The pictures line up with the text and the button, and the ring stands outside.
        .padding(.top, -AppearanceChoice.ring)
        .padding(.trailing, -AppearanceChoice.ring)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .semibold))
    }
}

/// A small window in the look it stands for.
private struct AppearanceChoice: View {
    /// How far the ring around the picked one stands out.
    static let ring = 4.0

    let choice: Appearance
    let isPicked: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 7) {
                picture
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(Color.softLine, lineWidth: 1) }
                    .padding(Self.ring)
                    .overlay {
                        if isPicked {
                            RoundedRectangle(cornerRadius: 14).strokeBorder(Color.softAccent, lineWidth: 2)
                        }
                    }
                Text(choice.title)
                    .font(.system(size: 12, weight: isPicked ? .medium : .regular))
                    .foregroundStyle(isPicked ? Color.softInk : Color.softSecondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10) }

    @ViewBuilder
    private var picture: some View {
        switch choice {
        case .light: SmallWindow().environment(\.colorScheme, .light)
        case .dark: SmallWindow().environment(\.colorScheme, .dark)
        case .mac:
            SmallWindow()
                .environment(\.colorScheme, .light)
                .overlay {
                    SmallWindow()
                        .environment(\.colorScheme, .dark)
                        .mask(alignment: .trailing) { Rectangle().frame(width: SmallWindow.pageWidth) }
                }
        }
    }
}

private struct SmallWindow: View {
    static let width = 88.0
    /// All but the list, which is where light turns to dark.
    static let pageWidth = 53.0

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.softHover)
                .overlay {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(Color.softLine, lineWidth: 1)
                }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 2.5) {
                        ForEach(0..<3, id: \.self) { _ in
                            Circle().fill(Color.softFaint).frame(width: 3, height: 3)
                        }
                    }
                    .padding(5)
                }
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(Color.softInk).frame(width: 26, height: 4)
                Capsule().fill(Color.softFill).frame(width: 36, height: 3)
                Capsule().fill(LinearGradient.softCoral).frame(width: 18, height: 6)
                    .padding(.top, 3)
            }
            .padding(.top, 7)
            Spacer(minLength: 0)
        }
        .padding(5)
        .frame(width: Self.width, height: 58)
        .background(Color.softSurface)
        .accessibilityHidden(true)
    }
}
