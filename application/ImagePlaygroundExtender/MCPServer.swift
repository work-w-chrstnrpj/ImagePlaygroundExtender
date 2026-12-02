import Foundation

/// The MCP side (ADR-0003): JSON-RPC 2.0 over stdio, one message per line. Holds no state; each `tools/call` goes to
/// `call`, which in the app's `--mcp` mode is the running app over the control socket.
struct MCPServer: Sendable {
    static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    let call: @Sendable (String, JSONValue) async -> ControlReply
    /// Told the client's name and version from `initialize` (`clientInfo`), so the app can show who is connected.
    let onInitialize: @Sendable (_ client: String, _ version: String) -> Void

    init(
        onInitialize: @escaping @Sendable (_ client: String, _ version: String) -> Void = { _, _ in },
        call: @escaping @Sendable (String, JSONValue) async -> ControlReply
    ) {
        self.onInitialize = onInitialize
        self.call = call
    }

    /// The reply line for one incoming line, or nil for a notification.
    func respond(to line: String) async -> String? {
        guard let message = JSONValue.parse(line), case .object = message else {
            return Self.error(id: .null, code: -32700, message: "Parse error").description
        }
        guard let method = message["method"]?.stringValue else {
            return message["id"] == nil ? nil : Self.error(id: message["id"] ?? .null, code: -32600, message: "Invalid request").description
        }
        // Notifications (no id) never get a reply.
        guard let id = message["id"] else { return nil }
        let params = message["params"] ?? .object([:])
        switch method {
        case "initialize":
            let requested = params["protocolVersion"]?.stringValue ?? ""
            onInitialize(params["clientInfo"]?["name"]?.stringValue ?? "", params["clientInfo"]?["version"]?.stringValue ?? "")
            return Self.result(id: id, .object([
                "protocolVersion": .string(Self.supportedVersions.contains(requested) ? requested : Self.supportedVersions[0]),
                "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
                "serverInfo": .object(["name": .string("image-playground-extender"), "version": .string("1.0")]),
                "instructions": .string(ControlTools.instructions),
            ])).description
        case "ping":
            return Self.result(id: id, .object([:])).description
        case "tools/list":
            return Self.result(id: id, .object(["tools": .array(ControlTools.all.map { tool in
                .object(["name": .string(tool.name), "description": .string(tool.description), "inputSchema": tool.inputSchema])
            })])).description
        case "tools/call":
            guard let name = params["name"]?.stringValue else {
                return Self.error(id: id, code: -32602, message: "tools/call needs a tool name").description
            }
            let reply = await call(name, params["arguments"] ?? .object([:]))
            let (text, isError) = switch reply {
            case .ok(let value): (value.description, false)
            case .failure(let message): (message, true)
            }
            return Self.result(id: id, .object([
                "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
                "isError": .bool(isError),
            ])).description
        default:
            return Self.error(id: id, code: -32601, message: "Method not found: \(method)").description
        }
    }

    private static func result(id: JSONValue, _ result: JSONValue) -> JSONValue {
        .object(["jsonrpc": .string("2.0"), "id": id, "result": result])
    }

    private static func error(id: JSONValue, code: Int, message: String) -> JSONValue {
        .object(["jsonrpc": .string("2.0"), "id": id, "error": .object(["code": .number(Double(code)), "message": .string(message)])])
    }

    /// `ImagePlaygroundExtender --mcp`: serves MCP on stdin/stdout until stdin closes, forwarding to the running app.
    static func runStdio(socketPath: String = ControlServer.defaultSocketPath) -> Never {
        let session = UUID().uuidString
        let client = ControlClient(socketPath: socketPath, session: session)
        let presence = PresenceLink(socketPath: socketPath, session: session)
        let server = MCPServer(onInitialize: { name, version in presence.start(client: name, version: version) }) { tool, arguments in
            await client.call(tool: tool, arguments: arguments)
        }
        Task.detached {
            do {
                for try await line in FileHandle.standardInput.bytes.lines {
                    guard let reply = await server.respond(to: line) else { continue }
                    FileHandle.standardOutput.write(Data((reply + "\n").utf8))
                }
            } catch {
                FileHandle.standardError.write(Data("ImagePlaygroundExtender --mcp: \(error)\n".utf8))
            }
            exit(0)
        }
        dispatchMain()
    }
}
