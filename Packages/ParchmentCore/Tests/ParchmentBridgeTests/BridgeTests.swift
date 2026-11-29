import Foundation
import ParchmentAgent
import Testing
@testable import ParchmentBridge

@Suite("MCP bridge")
struct BridgeTests {
    @Test func requestsAndResponsesRoundTripAsOneLine() throws {
        let request = BridgeRequest(id: 7, client: .claudeDesktop, tool: ToolCatalog.editDocument, arguments: [
            "path": .string("/tmp/plan.md"),
            "edits": .array([.object(["find": .string("500"), "replace_with": .string("750"), "nth": .number(2)])])
        ])
        let line = try BridgeCoding.line(request)
        #expect(line.last == 0x0A)
        #expect(line.dropLast().contains(0x0A) == false)
        let decoded = try BridgeCoding.decode(BridgeRequest.self, from: line.dropLast())
        #expect(decoded == request)

        let response = BridgeResponse(id: 7, text: "Applied 1 edit.\nNext line", isError: false)
        #expect(try BridgeCoding.decode(BridgeResponse.self, from: BridgeCoding.line(response).dropLast()) == response)
    }

    @Test func clientComesFromTheArgumentOrTheClientName() {
        #expect(BridgeClient(argument: "claude-desktop") == .claudeDesktop)
        #expect(BridgeClient(argument: nil, clientName: "claude-code") == .claudeCode)
        #expect(BridgeClient(argument: nil, clientName: "claude-ai") == .claudeDesktop)
        #expect(BridgeClient(argument: nil) == .claudeCode)
    }

    @Test func everyToolHasAnObjectSchemaWithItsRequiredProperties() {
        #expect(Set(ToolCatalog.all.map(\.name)).count == ToolCatalog.all.count)
        for tool in ToolCatalog.all {
            #expect(tool.inputSchema["type"]?.string == "object")
            let properties = tool.inputSchema["properties"]?.object ?? [:]
            for required in tool.inputSchema["required"]?.array ?? [] {
                #expect(properties[required.string ?? ""] != nil, "\(tool.name) requires an unknown property")
            }
        }
    }

    @Test func socketCarriesLinesBothWays() throws {
        let path = NSTemporaryDirectory() + "pb-\(UUID().uuidString.prefix(8)).sock"
        let server = try BridgeSocket.listen(at: path)
        defer { unlink(path) }
        let accepted = Task.detached { () throws -> String in
            let connection = try server.accept()
            let line = try connection.readLine() ?? Data()
            try connection.write(Data("echo:".utf8) + line + Data([0x0A]))
            return String(decoding: line, as: UTF8.self)
        }
        let client = try BridgeSocket.connect(to: path)
        try client.write(Data("hello\n".utf8))
        let reply = try client.readLine().map { String(decoding: $0, as: UTF8.self) }
        #expect(reply == "echo:hello")
        #expect(try awaitResult(accepted) == "hello")
    }

    private func awaitResult(_ task: Task<String, any Error>) throws -> String {
        let semaphore = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Result<String, any Error> = .success("")
        Task {
            result = await task.result
            semaphore.signal()
        }
        semaphore.wait()
        return try result.get()
    }
}
