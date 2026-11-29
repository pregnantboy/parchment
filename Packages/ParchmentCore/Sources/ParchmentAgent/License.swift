import Foundation

/// A Parchment license key: `PARCH-<payload>.<signature>`, both base64url. The payload is JSON naming
/// the buyer; the signature is Ed25519 over the payload bytes, made with the seller's private key and
/// checked with the public key built into the app, so keys work offline and can't be made up.
public struct LicenseKey: Equatable, Sendable {
    public struct Payload: Codable, Equatable, Sendable {
        public var product: String
        public var name: String?
        public var email: String
        /// ISO 8601 day, like "2026-11-29".
        public var issued: String

        public init(email: String, name: String? = nil, issued: String, product: String = LicenseKey.product) {
            self.product = product
            self.name = name
            self.email = email
            self.issued = issued
        }
    }

    public static let product = "parchment"
    public static let prefix = "PARCH-"

    public var payload: Payload
    public var payloadData: Data
    public var signature: Data

    public enum Failure: Error, Equatable, Sendable, CustomStringConvertible {
        case malformed
        case wrongProduct
        case badSignature

        public var description: String {
            switch self {
            case .malformed: "That doesn\u{2019}t look like a Parchment license key. Paste the whole key, starting with PARCH-."
            case .wrongProduct: "That key is for a different product."
            case .badSignature: "That key isn\u{2019}t valid. Check that it was copied completely."
            }
        }
    }

    /// Reads a key and checks its signature with `verify(signature, payload)`.
    public static func parse(_ string: String, verify: (Data, Data) -> Bool) -> Result<LicenseKey, Failure> {
        let trimmed = string.filter { !$0.isWhitespace }
        guard trimmed.hasPrefix(prefix) else { return .failure(.malformed) }
        let parts = trimmed.dropFirst(prefix.count).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let payloadData = base64URLDecode(String(parts[0])),
              let signature = base64URLDecode(String(parts[1])),
              let payload = try? JSONDecoder().decode(Payload.self, from: payloadData) else { return .failure(.malformed) }
        guard payload.product == product else { return .failure(.wrongProduct) }
        guard verify(signature, payloadData) else { return .failure(.badSignature) }
        return .success(LicenseKey(payload: payload, payloadData: payloadData, signature: signature))
    }

    /// The key text for a payload and its signature (used by the issuing script and tests).
    public static func format(payloadData: Data, signature: Data) -> String {
        prefix + base64URLEncode(payloadData) + "." + base64URLEncode(signature)
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func base64URLDecode(_ string: String) -> Data? {
        var base64 = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        return Data(base64Encoded: base64)
    }
}

/// Where someone stands: a personal build (no license needed), licensed, in the trial, or past it.
public enum LicenseStatus: Equatable, Sendable {
    case notRequired
    case licensed(LicenseKey.Payload)
    case trial(daysLeft: Int)
    case expired

    public static let trialDays = 14

    public static func make(required: Bool, key: LicenseKey?, firstLaunch: Date, now: Date) -> LicenseStatus {
        guard required else { return .notRequired }
        if let key { return .licensed(key.payload) }
        let elapsed = Int(now.timeIntervalSince(firstLaunch) / 86_400)
        let left = trialDays - max(0, elapsed)
        return left > 0 ? .trial(daysLeft: left) : .expired
    }
}
