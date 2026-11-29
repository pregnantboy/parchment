#!/usr/bin/env swift
// Makes Parchment's license signing keys and issues license keys. Runs on a Mac (CryptoKit).
//
//   swift scripts/license-tool.swift keygen
//       Prints a new private key (keep it secret, e.g. in a password manager or a CI secret) and the
//       public key to put in project.yml as ParchmentLicensePublicKey.
//
//   PARCHMENT_LICENSE_PRIVATE_KEY=<private key> swift scripts/license-tool.swift issue <email> [name]
//       Prints a license key for a buyer.

import CryptoKit
import Foundation

func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "keygen":
    let key = Curve25519.Signing.PrivateKey()
    print("Private key (secret):  \(key.rawRepresentation.base64EncodedString())")
    print("Public key (app):      \(key.publicKey.rawRepresentation.base64EncodedString())")
case "issue":
    guard arguments.count >= 2 else {
        print("usage: issue <email> [name]")
        exit(2)
    }
    guard let secret = ProcessInfo.processInfo.environment["PARCHMENT_LICENSE_PRIVATE_KEY"],
          let raw = Data(base64Encoded: secret),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        print("Set PARCHMENT_LICENSE_PRIVATE_KEY to the private key from keygen.")
        exit(2)
    }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withFullDate]
    var payload: [String: String] = ["product": "parchment", "email": arguments[1], "issued": formatter.string(from: Date())]
    if arguments.count >= 3 { payload["name"] = arguments[2...].joined(separator: " ") }
    let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    let signature = try key.signature(for: data)
    print("PARCH-" + base64URL(data) + "." + base64URL(signature))
default:
    print("usage: license-tool.swift keygen | issue <email> [name]")
    exit(2)
}
