import SwiftUI

/// Entry point. `ImagePlaygroundExtender --mcp` runs the MCP server for agents (ADR-0003) instead of the window.
@main
enum Main {
    static func main() {
        if CommandLine.arguments.dropFirst().contains("--mcp") {
            MCPServer.runStdio()
        }
        ImagePlaygroundExtenderApp.main()
    }
}
