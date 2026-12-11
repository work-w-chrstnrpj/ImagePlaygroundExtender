import SwiftUI

/// Entry point. `ImagePlaygroundExtender --mcp` runs the MCP server for agents (ADR-0003) instead of the window;
/// `--resume-check` is the resume launch agent's check (ticket 18).
@main
enum Main {
    static func main() {
        if CommandLine.arguments.dropFirst().contains("--mcp") {
            MCPServer.runStdio()
        }
        // The launch agent's check (ticket 18#AC5): open Extender when a queued try is due, then exit.
        if CommandLine.arguments.dropFirst().contains("--resume-check") {
            ResumeAgent.checkAndOpen(queueFile: PresetStore().resumeQueueFile)
            exit(0)
        }
        ImagePlaygroundExtenderApp.main()
    }
}
