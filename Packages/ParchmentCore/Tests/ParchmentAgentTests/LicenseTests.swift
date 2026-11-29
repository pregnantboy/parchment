import Foundation
import Testing
@testable import ParchmentAgent

@Suite("License keys and trial")
struct LicenseTests {
    /// Stands in for Ed25519 in tests: the "signature" is the payload reversed.
    private func sign(_ data: Data) -> Data { Data(data.reversed()) }
    private func verify(_ signature: Data, _ payload: Data) -> Bool { signature == sign(payload) }

    private func key(_ payload: LicenseKey.Payload) throws -> String {
        let data = try JSONEncoder().encode(payload)
        return LicenseKey.format(payloadData: data, signature: sign(data))
    }

    @Test func validKeyParsesWithWhitespaceAround() throws {
        let payload = LicenseKey.Payload(email: "a@example.com", name: "Ada", issued: "2026-11-29")
        let text = "  " + (try key(payload)) + "\n"
        let parsed = try LicenseKey.parse(text, verify: verify).get()
        #expect(parsed.payload == payload)
    }

    @Test func badKeysAreRefusedWithAReason() throws {
        #expect(LicenseKey.parse("hello", verify: verify) == .failure(.malformed))
        #expect(LicenseKey.parse("PARCH-abc", verify: verify) == .failure(.malformed))
        let other = try key(LicenseKey.Payload(email: "a@example.com", issued: "2026-11-29", product: "other"))
        #expect(LicenseKey.parse(other, verify: verify) == .failure(.wrongProduct))
        let good = try key(LicenseKey.Payload(email: "a@example.com", issued: "2026-11-29"))
        let tampered = String(good.dropLast(2)) + "AA"
        #expect(LicenseKey.parse(tampered, verify: verify) == .failure(.badSignature))
    }

    @Test func base64URLRoundTrips() {
        for length in 0..<10 {
            let data = Data((0..<length).map { UInt8(($0 * 97) % 256) } + [0xFB, 0xFF])
            #expect(LicenseKey.base64URLDecode(LicenseKey.base64URLEncode(data)) == data)
        }
    }

    @Test func trialCountsDownThenExpires() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        func status(afterDays days: Double) -> LicenseStatus {
            LicenseStatus.make(required: true, key: nil, firstLaunch: start, now: start.addingTimeInterval(days * 86_400))
        }
        #expect(status(afterDays: 0) == .trial(daysLeft: 14))
        #expect(status(afterDays: 13.5) == .trial(daysLeft: 1))
        #expect(status(afterDays: 14) == .expired)
        #expect(LicenseStatus.make(required: false, key: nil, firstLaunch: start, now: start.addingTimeInterval(100 * 86_400)) == .notRequired)
    }
}
