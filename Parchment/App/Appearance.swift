import AppKit

/// Light or dark for every window of the app, or whatever the Mac is set to.
enum Appearance: String, CaseIterable, Identifiable {
    case mac, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .mac: "Match Mac"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    static var saved: Appearance {
        UserDefaults.standard.string(forKey: PreferenceKey.appearance).flatMap(Appearance.init) ?? .mac
    }

    func apply() {
        NSApp.appearance = switch self {
        case .mac: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
