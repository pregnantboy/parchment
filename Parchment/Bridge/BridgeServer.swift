import Foundation
import ParchmentBridge

/// Listens on Parchment's local socket for tool calls from the `parchment-mcp` helper, which Claude
/// Code and Claude Desktop start. Each connection carries request lines and gets one response line each.
///
/// Waiting on the socket blocks, so the listener and each connection get their own thread rather than
/// tying up Swift's shared concurrency threads. The tools themselves run on the main actor.
final class BridgeServer {
    static let shared = BridgeServer()

    private var listener: BridgeSocket?

    private init() {}

    func start() {
        guard listener == nil else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        try? FileManager.default.createDirectory(at: BridgeLocation.folder(home: home), withIntermediateDirectories: true)
        guard let socket = try? BridgeSocket.listen(at: BridgeLocation.socketURL(home: home).path) else { return }
        listener = socket
        let thread = Thread {
            Self.acceptLoop(socket)
        }
        thread.name = "Parchment MCP bridge"
        thread.start()
    }

    private nonisolated static func acceptLoop(_ listener: BridgeSocket) {
        while true {
            guard let connection = try? listener.accept() else { continue }
            let thread = Thread {
                serve(connection)
            }
            thread.name = "Parchment MCP connection"
            thread.start()
        }
    }

    private nonisolated static func serve(_ connection: BridgeSocket) {
        while let line = try? connection.readLine() {
            let response: BridgeResponse
            if let request = try? BridgeCoding.decode(BridgeRequest.self, from: line) {
                response = runOnMainActor(request)
            } else {
                response = BridgeResponse(id: 0, text: "Parchment could not read that request.", isError: true)
            }
            guard let data = try? BridgeCoding.line(response), (try? connection.write(data)) != nil else { return }
        }
    }

    /// Runs a tool call on the main actor and waits for its answer on this connection's thread.
    private nonisolated static func runOnMainActor(_ request: BridgeRequest) -> BridgeResponse {
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResponseBox()
        Task { @MainActor in
            box.response = await ToolHandlers.handle(request)
            semaphore.signal()
        }
        semaphore.wait()
        return box.response ?? BridgeResponse(id: request.id, text: "Parchment didn\u{2019}t answer.", isError: true)
    }
}

/// Carries a response from the main actor back to a connection thread; the semaphore orders the access.
nonisolated private final class ResponseBox: @unchecked Sendable {
    var response: BridgeResponse?
}
