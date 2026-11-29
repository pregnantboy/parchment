import Foundation
import ParchmentAgent
import ParchmentBridge
import MCP

/// Sends tool calls to the Parchment app, one connection per call.
actor AppRelay {
    private let clientArgument: String?
    private var clientName: String?
    private var nextID = 1
    private let socketPath = BridgeLocation.socketURL(home: FileManager.default.homeDirectoryForCurrentUser).path

    init(clientArgument: String?) {
        self.clientArgument = clientArgument
    }

    func setClientName(_ name: String) {
        clientName = name
    }

    func call(tool: String, arguments: [String: JSONValue]) async -> BridgeResponse {
        let id = nextID
        nextID += 1
        let request = BridgeRequest(
            id: id,
            client: BridgeClient(argument: clientArgument, clientName: clientName),
            tool: tool,
            arguments: arguments
        )
        do {
            let socket = try await connect()
            return try await Task.detached {
                try socket.write(BridgeCoding.line(request))
                guard let line = try socket.readLine() else { throw BridgeSocket.Failure.closed }
                return try BridgeCoding.decode(BridgeResponse.self, from: line)
            }.value
        } catch {
            return BridgeResponse(
                id: id,
                text: "Parchment could not be reached (\(error)). Ask the user to open Parchment, then try again.",
                isError: true
            )
        }
    }

    /// Connects, starting Parchment in the background and waiting up to 8 seconds when it isn't running.
    private func connect() async throws -> BridgeSocket {
        if let socket = try? BridgeSocket.connect(to: socketPath) {
            return socket
        }
        launchApp()
        var lastError: any Error = BridgeSocket.Failure.closed
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(200))
            do {
                return try BridgeSocket.connect(to: socketPath)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// Opens the app this helper is bundled in (…/Parchment.app/Contents/MacOS/parchment-mcp),
    /// or Parchment by its bundle id, without bringing it to the front.
    private nonisolated func launchApp() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        if bundle.pathExtension == "app" {
            process.arguments = ["-g", bundle.path]
        } else {
            process.arguments = ["-g", "-b", BridgeLocation.bundleIdentifier]
        }
        try? process.run()
        process.waitUntilExit()
    }
}

/// Converts between Parchment's JSON values and the MCP SDK's.
enum MCPValue {
    static func from(_ value: JSONValue) -> Value {
        switch value {
        case .null: .null
        case .bool(let bool): .bool(bool)
        case .number(let number):
            number == number.rounded() && abs(number) < 1e15 ? .int(Int(number)) : .double(number)
        case .string(let string): .string(string)
        case .array(let array): .array(array.map(from))
        case .object(let object): .object(object.mapValues(from))
        }
    }

    static func json(_ value: Value) -> JSONValue {
        switch value {
        case .null: .null
        case .bool(let bool): .bool(bool)
        case .int(let int): .number(Double(int))
        case .double(let double): .number(double)
        case .string(let string): .string(string)
        case .data(_, let data): .string(data.base64EncodedString())
        case .array(let array): .array(array.map(json))
        case .object(let object): .object(object.mapValues(json))
        }
    }
}
