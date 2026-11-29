// swift-tools-version: 6.2
import PackageDescription

/// The command Claude Code and Claude Desktop start to use Parchment's tools. It speaks MCP over
/// stdio and relays each call to the running app over a local socket. Bundled in Parchment.app.
let package = Package(
    name: "ParchmentMCP",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "parchment-mcp", targets: ["parchment-mcp"])
    ],
    dependencies: [
        .package(path: "../ParchmentCore"),
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "0.12.0")
    ],
    targets: [
        .executableTarget(
            name: "parchment-mcp",
            dependencies: [
                .product(name: "ParchmentBridge", package: "ParchmentCore"),
                .product(name: "ParchmentAgent", package: "ParchmentCore"),
                .product(name: "MCP", package: "swift-sdk")
            ]
        )
    ]
)
