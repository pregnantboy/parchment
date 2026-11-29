import Foundation
import MCP
import ParchmentAgent
import ParchmentBridge

// parchment-mcp [--client claude-code|claude-desktop]
//
// Speaks MCP on stdin and stdout. Each tool call goes to the Parchment app over its local socket,
// starting the app in the background first when it is not running.

let arguments = CommandLine.arguments
let clientArgument = arguments.firstIndex(of: "--client").flatMap { index in
    arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
}

let relay = AppRelay(clientArgument: clientArgument)

let server = Server(
    name: "parchment",
    version: "1.0.0",
    instructions: ToolCatalog.instructions,
    capabilities: .init(tools: .init(listChanged: false))
)

await server.withMethodHandler(ListTools.self) { _ in
    ListTools.Result(tools: ToolCatalog.all.map { spec in
        Tool(
            name: spec.name,
            description: spec.description,
            inputSchema: MCPValue.from(spec.inputSchema),
            annotations: .init(readOnlyHint: spec.readOnly, destructiveHint: false, openWorldHint: false)
        )
    })
}

await server.withMethodHandler(CallTool.self) { params in
    let arguments = ((params.arguments ?? nil) ?? [:]).mapValues(MCPValue.json)
    let response = await relay.call(tool: params.name, arguments: arguments)
    return CallTool.Result(content: [.text(text: response.text, annotations: nil, _meta: nil)], isError: response.isError)
}

let transport = StdioTransport()
try await server.start(transport: transport) { clientInfo, _ in
    await relay.setClientName(clientInfo.name)
}
await server.waitUntilCompleted()
