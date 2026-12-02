import Foundation
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

/// Collects the control socket's events.
private final class EventLog: Sendable {
    private let events = Mutex<[ControlEvent]>([])
    var all: [ControlEvent] { events.withLock { $0 } }
    func add(_ event: ControlEvent) { events.withLock { $0.append(event) } }

    /// Waits up to `seconds` for an event matching `match`.
    func wait(seconds: Double = 5, for match: (ControlEvent) -> Bool) async -> Bool {
        let deadline = Date.now.addingTimeInterval(seconds)
        while Date.now < deadline {
            if all.contains(where: match) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }
}

private func socketPath() -> (folder: URL, path: String) {
    let folder = FileManager.default.temporaryDirectory.appending(path: "ipe-p-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
    return (folder, folder.appending(path: "c.sock").path)
}

private func isConnected(_ session: String) -> (ControlEvent) -> Bool {
    { if case .connected(session, _, _) = $0 { true } else { false } }
}

private func isDisconnected(_ session: String) -> (ControlEvent) -> Bool {
    { $0 == .disconnected(session: session) }
}

@MainActor
@Suite("image-playground-extender/12 agent status")
struct AgentStatusModelTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("image-playground-extender/12#AC1 shows the connected client's name, or No agent")
    func connectedName() {
        let status = AgentStatus()
        #expect(status.summary == "No agent")
        #expect(!status.isConnected)
        status.apply(.connected(session: "a", client: "claude-code", version: "2.1"), at: start)
        #expect(status.summary == "Connected: Claude Code")
        #expect(status.detail().contains("Claude Code, connected since"))
        status.apply(.disconnected(session: "a"))
        #expect(status.summary == "No agent")
    }

    @Test("image-playground-extender/12#AC1 client names are made readable")
    func displayNames() {
        #expect(AgentStatus.displayName(client: "claude-code") == "Claude Code")
        #expect(AgentStatus.displayName(client: "Claude Desktop") == "Claude")
        #expect(AgentStatus.displayName(client: "codex-mcp-client") == "Codex")
        #expect(AgentStatus.displayName(client: "my-agent") == "my-agent")
        #expect(AgentStatus.displayName(client: "") == "Agent")
    }

    @Test("image-playground-extender/12#AC2 a running tool shows as Working, and recent actions list times")
    func working() {
        let status = AgentStatus()
        status.apply(.connected(session: "a", client: "claude-code", version: ""), at: start)
        status.apply(.began(tool: "generate", session: "a"), at: start)
        #expect(status.summary == "Working: Generate")
        #expect(status.isWorking)
        status.apply(.ended(tool: "generate", session: "a", ok: true))
        #expect(status.summary == "Connected: Claude Code")
        for _ in 0..<3 {
            status.apply(.began(tool: "get_run_status", session: "a"), at: start.addingTimeInterval(5))
            status.apply(.ended(tool: "get_run_status", session: "a", ok: true))
        }
        status.apply(.began(tool: "export", session: "a"), at: start.addingTimeInterval(9))
        status.apply(.ended(tool: "export", session: "a", ok: false))
        #expect(status.recent.map(\.tool) == ["generate", "get_run_status", "export"])
        let time = Date.FormatStyle.dateTime.hour().minute().second()
        let detail = status.detail(timeFormat: time)
        #expect(detail.contains("\(start.formatted(time))  Generate"))
        #expect(detail.contains("Get run status ×3"))
        #expect(detail.contains("Export (failed)"))
    }

    @Test("image-playground-extender/12#AC2 only the last few actions are kept")
    func recentLimit() {
        let status = AgentStatus()
        for index in 0..<10 {
            status.apply(.began(tool: "tool_\(index)", session: nil))
            status.apply(.ended(tool: "tool_\(index)", session: nil, ok: true))
        }
        #expect(status.recent.count == AgentStatus.recentLimit)
        #expect(status.recent.last?.tool == "tool_9")
    }

    @Test("image-playground-extender/12#AC4 several agents show as a count; one leaving clears its work")
    func severalAgents() {
        let status = AgentStatus()
        status.apply(.connected(session: "a", client: "claude-code", version: ""))
        status.apply(.connected(session: "b", client: "codex", version: ""))
        #expect(status.summary == "2 agents")
        status.apply(.began(tool: "generate", session: "b"))
        status.apply(.disconnected(session: "b"))
        #expect(status.summary == "Connected: Claude Code")
        #expect(!status.isWorking)
    }
}

@Suite("image-playground-extender/12 agent presence", .timeLimit(.minutes(1)))
struct AgentPresenceTests {

    @Test("image-playground-extender/12#AC1 MCP initialize passes the client's name and version on")
    func initializeReportsClient() async {
        let seen = Mutex<[String]>([])
        let server = MCPServer(onInitialize: { name, version in seen.withLock { $0.append("\(name) \(version)") } }) { _, _ in .ok(.null) }
        _ = await server.respond(to: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"claude-code","version":"2.1"}}}"#)
        #expect(seen.withLock { $0 } == ["claude-code 2.1"])
    }

    @Test("image-playground-extender/12#AC3 the app hears an agent connect and leave; tool calls carry its session")
    func connectAndLeave() async throws {
        let (folder, path) = socketPath(); defer { try? FileManager.default.removeItem(at: folder) }
        let log = EventLog()
        let server = ControlServer(socketPath: path, onEvent: log.add) { _, _ in .ok(.null) }
        try server.start(); defer { server.stop() }

        let link = PresenceLink(socketPath: path, session: "s1")
        link.start(client: "claude-code", version: "2.1")
        #expect(await log.wait(for: isConnected("s1")))
        #expect(log.all.contains(.connected(session: "s1", client: "claude-code", version: "2.1")))

        _ = await ControlClient(socketPath: path, session: "s1").call(tool: "list_presets", arguments: .object([:]))
        #expect(log.all.contains(.began(tool: "list_presets", session: "s1")))
        #expect(log.all.contains(.ended(tool: "list_presets", session: "s1", ok: true)))

        link.stop()
        #expect(await log.wait(seconds: 3, for: isDisconnected("s1")))
    }

    @Test("image-playground-extender/12#AC3 an agent started before the app connects once the app opens")
    func reconnectsWhenAppOpens() async throws {
        let (folder, path) = socketPath(); defer { try? FileManager.default.removeItem(at: folder) }
        let link = PresenceLink(socketPath: path, session: "s2")
        link.retryInterval = 0.1
        link.start(client: "codex", version: "1")
        defer { link.stop() }
        try await Task.sleep(for: .milliseconds(300)) // app closed: nothing to connect to

        let log = EventLog()
        let server = ControlServer(socketPath: path, onEvent: log.add) { _, _ in .ok(.null) }
        try server.start()
        #expect(await log.wait(for: isConnected("s2")))

        server.stop() // the app quits: the agent sees it and keeps trying
        #expect(await log.wait(for: isDisconnected("s2")))
        let again = EventLog()
        let reopened = ControlServer(socketPath: path, onEvent: again.add) { _, _ in .ok(.null) }
        try reopened.start(); defer { reopened.stop() }
        #expect(await again.wait(for: isConnected("s2")))
    }

    @Test("image-playground-extender/12#AC4 open presence connections never hold up tool calls")
    func presenceDoesNotBlock() async throws {
        let (folder, path) = socketPath(); defer { try? FileManager.default.removeItem(at: folder) }
        let log = EventLog()
        let server = ControlServer(socketPath: path, onEvent: log.add) { _, _ in .ok(.string("pong")) }
        try server.start(); defer { server.stop() }
        let links = (1...3).map { PresenceLink(socketPath: path, session: "p\($0)") }
        defer { links.forEach { $0.stop() } }
        for link in links { link.start(client: "claude-code", version: "") }
        for index in 1...3 { #expect(await log.wait(for: isConnected("p\(index)"))) }

        let started = ContinuousClock.now
        let reply = await ControlClient(socketPath: path).call(tool: "ping", arguments: .object([:]))
        #expect(reply.value == .string("pong"))
        #expect(ContinuousClock.now - started < .seconds(1))
    }
}

@Suite("image-playground-extender/12 app icon and docs")
struct AgentIndicatorBundleTests {
    @Test("image-playground-extender/12#AC5 the app ships the new icon (AppIcon in the asset catalog and as icns)")
    func appIcon() {
        let app = Bundle.main
        #expect(app.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "AppIcon")
        #expect(app.url(forResource: "AppIcon", withExtension: "icns") != nil)
        #expect(app.url(forResource: "Assets", withExtension: "car") != nil)
    }

    @Test("image-playground-extender/12#AC6 docs/agents.md explains the connection status")
    func docs() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let doc = try String(contentsOf: repoRoot.appending(path: "docs/agents.md"), encoding: .utf8)
        #expect(doc.contains("Connected: Claude Code"))
        #expect(doc.contains("Working:"))
        #expect(doc.contains("No agent"))
    }
}
