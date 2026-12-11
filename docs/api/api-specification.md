# API Specification

> Status: CURRENT (pointer)

Reference doc: describes the system as it is now. Updated by `update-docs` when a ticket changes it, not before. Team-supplied versions go in `docs/inputs/`.

Image Playground Extender has no HTTP API. Its only callable contract is the MCP server built into the app (`ImagePlaygroundExtender --mcp`), which forwards tool calls to the running app over a local socket only the owner's account can open.

- Tools, arguments, results and errors: [docs/agents.md](../agents.md).
- Why and how it is built: [ADR-0003](../adr/0003-agent-control-over-mcp.md), [ADR-0004](../adr/0004-extender-accepts-images-for-autonomous-runs.md), and the MCP section of [docs/architecture.md](../architecture.md).
- The Pack JSON the tools take and return: [docs/pack-format.md](../pack-format.md).
- Code: `application/ImagePlaygroundExtender/MCPServer.swift` (stdio side), `ControlHandler.swift` (tool handling in the app). Tests: `tests/ImagePlaygroundExtenderTests/AgentControlTests.swift` and the ticket 14, 17 and 18 suites.
