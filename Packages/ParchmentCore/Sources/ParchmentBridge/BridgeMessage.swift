import Foundation
import ParchmentAgent

/// Which Claude is calling Parchment's tools. Edits and comments are attributed to it.
public enum BridgeClient: String, Codable, Sendable {
    case claudeCode = "claude-code"
    case claudeDesktop = "claude-desktop"

    /// Read from the helper's `--client` argument, or guessed from the MCP client's own name.
    public init(argument: String?, clientName: String? = nil) {
        if let argument, let client = BridgeClient(rawValue: argument) {
            self = client
        } else if let name = clientName?.lowercased(), name.contains("code") {
            self = .claudeCode
        } else if clientName != nil {
            self = .claudeDesktop
        } else {
            self = .claudeCode
        }
    }
}

/// A tool call, sent by the MCP helper to the app as one line of JSON.
public struct BridgeRequest: Codable, Sendable, Equatable {
    public var id: Int
    public var client: BridgeClient
    public var tool: String
    public var arguments: [String: JSONValue]

    public init(id: Int, client: BridgeClient, tool: String, arguments: [String: JSONValue]) {
        self.id = id
        self.client = client
        self.tool = tool
        self.arguments = arguments
    }
}

/// The app's answer: text for Claude to read, and whether the call failed.
public struct BridgeResponse: Codable, Sendable, Equatable {
    public var id: Int
    public var text: String
    public var isError: Bool

    public init(id: Int, text: String, isError: Bool = false) {
        self.id = id
        self.text = text
        self.isError = isError
    }
}

public enum BridgeCoding {
    /// One message as a line of JSON, newline included.
    public static func line<Message: Encodable>(_ message: Message) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(message)
        data.append(0x0A)
        return data
    }

    public static func decode<Message: Decodable>(_ type: Message.Type, from line: Data) throws -> Message {
        try JSONDecoder().decode(type, from: line)
    }
}

/// Where the app listens: `~/Library/Application Support/Parchment/mcp.sock`.
public enum BridgeLocation {
    public static func folder(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/Parchment", isDirectory: true)
    }

    public static func socketURL(home: URL) -> URL {
        folder(home: home).appendingPathComponent("mcp.sock")
    }

    public static let bundleIdentifier = "app.parchment.Parchment"
}
