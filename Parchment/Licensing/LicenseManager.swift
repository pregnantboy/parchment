import AppKit
import CryptoKit
import SwiftUI
import Observation
import ParchmentAgent

/// The license and trial. Off in personal builds: it only counts days and asks for a key when the app's
/// Info.plist sets `ParchmentRequiresLicense` and carries the public key that checks keys.
@Observable
final class LicenseManager {
    static let shared = LicenseManager()

    private(set) var status: LicenseStatus = .notRequired

    private static let keyDefault = "licenseKey"
    private static let firstLaunchDefault = "firstLaunchDate"

    private let info = Bundle.main.infoDictionary ?? [:]

    private init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.firstLaunchDefault) == nil {
            defaults.set(Date(), forKey: Self.firstLaunchDefault)
        }
        refresh()
    }

    /// Licenses are checked only when the build asks for them and knows the public key.
    var isRequired: Bool {
        (info["ParchmentRequiresLicense"] as? Bool ?? false) && publicKey != nil
    }

    /// Where Buy goes, from `ParchmentStoreURL`.
    var storeURL: URL? {
        (info["ParchmentStoreURL"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
    }

    private var publicKey: Curve25519.Signing.PublicKey? {
        guard let base64 = info["ParchmentLicensePublicKey"] as? String, !base64.isEmpty,
              let data = Data(base64Encoded: base64) else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: data)
    }

    func refresh() {
        let defaults = UserDefaults.standard
        let firstLaunch = defaults.object(forKey: Self.firstLaunchDefault) as? Date ?? Date()
        let key = defaults.string(forKey: Self.keyDefault).flatMap { try? parse($0).get() }
        status = LicenseStatus.make(required: isRequired, key: key, firstLaunch: firstLaunch, now: Date())
    }

    /// Checks and stores a key. Returns why it was refused, or `nil` when it was accepted.
    func enter(_ text: String) -> String? {
        switch parse(text) {
        case .failure(let failure):
            return failure.description
        case .success:
            UserDefaults.standard.set(text.filter { !$0.isWhitespace }, forKey: Self.keyDefault)
            refresh()
            return nil
        }
    }

    func removeKey() {
        UserDefaults.standard.removeObject(forKey: Self.keyDefault)
        refresh()
    }

    func buy() {
        if let storeURL { NSWorkspace.shared.open(storeURL) }
    }

    private func parse(_ text: String) -> Result<LicenseKey, LicenseKey.Failure> {
        let key = publicKey
        return LicenseKey.parse(text) { signature, payload in
            key?.isValidSignature(signature, for: payload) ?? false
        }
    }
}

/// Settings > License.
struct LicenseSection: View {
    @State private var entry = ""
    @State private var message: String?

    var body: some View {
        let manager = LicenseManager.shared
        Section("License") {
            switch manager.status {
            case .notRequired:
                Text("This copy of Parchment doesn\u{2019}t need a license.")
                    .foregroundStyle(.secondary)
            case .licensed(let payload):
                LabeledContent("Licensed to", value: payload.name.map { "\($0) (\(payload.email))" } ?? payload.email)
                Button("Remove License", role: .destructive) { manager.removeKey() }
            case .trial(let daysLeft):
                trialRow(daysLeft: daysLeft)
            case .expired:
                trialRow(daysLeft: 0)
            }
        }
    }

    @ViewBuilder
    private func trialRow(daysLeft: Int) -> some View {
        let manager = LicenseManager.shared
        Text(daysLeft > 0 ? "Free trial: \(daysLeft) day\(daysLeft == 1 ? "" : "s") left." : "Your free trial has ended.")
        TextField("License key", text: $entry, prompt: Text("PARCH-\u{2026}"))
        if let message {
            Text(message).foregroundStyle(Color(nsColor: Palette.accent))
        }
        HStack {
            if manager.storeURL != nil {
                Button("Buy Parchment\u{2026}") { manager.buy() }
            }
            Spacer()
            Button("Enter Key") { message = manager.enter(entry) }
                .disabled(entry.isEmpty)
        }
    }
}
