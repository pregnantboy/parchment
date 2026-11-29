import Foundation
import ParchmentBridge

/// Listens on Parchment's local socket for tool calls from the `parchment-mcp` helper, which Claude
/// Code and Claude Desktop start. Each connection carries one request line and gets one response line.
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
        Task.detached {
            await Self.acceptLoop(socket)
        }
    }

    private nonisolated static func acceptLoop(_ listener: BridgeSocket) async {
        while true {
            guard let connection = try? listener.accept() else { continue }
            Task.detached {
                await serve(connection)
            }
        }
    }

    private nonisolated static func serve(_ connection: BridgeSocket) async {
        while let line = try? connection.readLine() {
            let response: BridgeResponse
            if let request = try? BridgeCoding.decode(BridgeRequest.self, from: line) {
                response = await ToolHandlers.handle(request)
            } else {
                response = BridgeResponse(id: 0, text: "Parchment could not read that request.", isError: true)
            }
            guard let data = try? BridgeCoding.line(response), (try? connection.write(data)) != nil else { return }
        }
    }
}
