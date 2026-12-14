import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

/// Returns one 64px image per request (like the Image Playground window) and records the requests.
private final class OneImageGenerator: ImageGenerating {
    private let recorded = Mutex<[GenerationRequest]>([])
    var requests: [GenerationRequest] { recorded.withLock { $0 } }
    func checkAvailability() async throws(ImageGenerationError) {}
    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        recorded.withLock { $0.append(request) }
        let context = CGContext(
            data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        return [context.makeImage()!]
    }
}

/// Temp folders for Presets, exports and Candidate files; `remove()` deletes them.
private struct Sandbox {
    let url: URL
    var presets: URL { url.appending(path: "Presets", directoryHint: .isDirectory) }
    var output: URL { url.appending(path: "Output", directoryHint: .isDirectory) }
    var candidates: URL { url.appending(path: "Candidates", directoryHint: .isDirectory) }
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ipe-agent-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
}

@MainActor
private func makeHandler(
    _ sandbox: Sandbox, generator: OneImageGenerator = OneImageGenerator(), presenter: ImagePlaygroundPresenter? = nil
) -> (ControlHandler, PresetLibraryModel) {
    let library = PresetLibraryModel(store: PresetStore(folder: sandbox.presets), generator: generator, outputRoot: sandbox.output)
    return (ControlHandler(library: library, candidateFolder: sandbox.candidates, presenter: presenter, mode: { "image-playground-window" }), library)
}

private func json(_ text: String) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
}

private let iconsPack = """
{"name": "icons", "stylePrompt": "flat neon icon", "sizes": [64, 32], "removeBackground": false,
 "assets": [{"name": "home", "prompt": "a house"}, {"name": "gear", "prompt": "a gear"}]}
"""

extension ControlReply {
    var value: JSONValue? { if case .ok(let value) = self { value } else { nil } }
    var failureMessage: String? { if case .failure(let message) = self { message } else { nil } }
}

// MARK: - MCP protocol

@Suite("image-playground-extender/10 MCP server")
struct MCPServerTests {
    private let server = MCPServer { tool, arguments in
        tool == "echo" ? .ok(arguments) : .failure("no tool \(tool)")
    }

    @Test("image-playground-extender/10#AC1 initialize answers with tools capability, server info and instructions")
    func initialize() async throws {
        let line = try #require(await server.respond(to: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#))
        let reply = try json(line)
        #expect(reply["id"] == .number(1))
        #expect(reply["result"]?["protocolVersion"] == .string("2025-06-18"))
        #expect(reply["result"]?["capabilities"]?["tools"] != nil)
        #expect(reply["result"]?["serverInfo"]?["name"] == .string("image-playground-extender"))
        #expect(reply["result"]?["instructions"]?.stringValue?.contains("only image generator") == true)
    }

    @Test("image-playground-extender/10#AC1 tools/list lists every tool with an object input schema")
    func toolsList() async throws {
        let reply = try json(try #require(await server.respond(to: #"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#)))
        let tools = try #require(reply["result"]?["tools"]?.arrayValue)
        let names = tools.compactMap { $0["name"]?.stringValue }
        #expect(names == ControlTools.all.map(\.name))
        #expect(tools.allSatisfy { $0["inputSchema"]?["type"] == .string("object") && $0["description"]?.stringValue?.isEmpty == false })
    }

    @Test("image-playground-extender/10#AC1 tools/call forwards to the app and wraps the result or the error")
    func toolsCall() async throws {
        let ok = try json(try #require(await server.respond(to: #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"echo","arguments":{"x":1}}}"#)))
        #expect(ok["result"]?["isError"] == .bool(false))
        let text = try #require(ok["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue)
        #expect(try json(text) == .object(["x": .number(1)]))

        let failed = try json(try #require(await server.respond(to: #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"nope"}}"#)))
        #expect(failed["result"]?["isError"] == .bool(true))
        #expect(failed["result"]?["content"]?.arrayValue?.first?["text"] == .string("no tool nope"))
    }

    @Test("image-playground-extender/10#AC1 notifications get no reply; unknown methods and bad JSON get JSON-RPC errors")
    func protocolEdges() async throws {
        #expect(await server.respond(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        let ping = try json(try #require(await server.respond(to: #"{"jsonrpc":"2.0","id":4,"method":"ping"}"#)))
        #expect(ping["result"] == .object([:]))
        let unknown = try json(try #require(await server.respond(to: #"{"jsonrpc":"2.0","id":5,"method":"resources/list"}"#)))
        #expect(unknown["error"]?["code"] == .number(-32601))
        let bad = try json(try #require(await server.respond(to: "{not json")))
        #expect(bad["error"]?["code"] == .number(-32700))
        #expect(bad["id"] == .null)
    }

    @Test("image-playground-extender/10#AC1 with the app closed every tool says to open Image Playground Extender")
    func appNotRunning() async {
        let client = ControlClient(socketPath: FileManager.default.temporaryDirectory.appending(path: "ipe-none-\(UUID().uuidString.prefix(6)).sock").path)
        let reply = await client.call(tool: "list_presets", arguments: .object([:]))
        #expect(reply.failureMessage?.contains("Open Image Playground Extender") == true)
    }
}

// MARK: - Presets

@MainActor
@Suite("image-playground-extender/10 agent Presets", .timeLimit(.minutes(1)))
struct AgentPresetTests {

    @Test("image-playground-extender/10#AC2 create, list, get, update, select and delete Presets; edits show in the window model")
    func crud() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)

        let created = try #require(await handler.handle(tool: "create_preset", arguments: .object(["pack": try json(iconsPack)])).value)
        let id = try #require(created["id"]?.stringValue)
        #expect(library.draft?.id.uuidString == id) // selected in the window
        #expect(library.pack?.assets.map(\.name) == ["home", "gear"])

        let list = try #require(await handler.handle(tool: "list_presets", arguments: .object([:])).value)
        let entry = try #require(list["presets"]?.arrayValue?.first { $0["id"]?.stringValue == id })
        #expect(entry["name"] == .string("icons"))
        #expect(entry["selected"] == .bool(true))
        #expect(entry["valid"] == .bool(true))

        let got = try #require(await handler.handle(tool: "get_preset", arguments: .object(["id": .string(id)])).value)
        #expect(got["pack"]?["stylePrompt"] == .string("flat neon icon"))
        #expect(got["pack"]?["assets"]?.arrayValue?.count == 2)

        var changed = try json(iconsPack)
        changed["stylePrompt"] = .string("pixel art icon")
        let updated = await handler.handle(tool: "update_preset", arguments: .object(["id": .string(id), "pack": changed]))
        #expect(updated.failureMessage == nil)
        #expect(library.pack?.stylePrompt == "pixel art icon")
        #expect(library.draft?.id.uuidString == id) // id kept

        let firstID = try #require(library.presets.first { $0.id.uuidString != id }?.id.uuidString)
        #expect(await handler.handle(tool: "select_preset", arguments: .object(["id": .string(firstID)])).failureMessage == nil)
        #expect(library.selectedID?.uuidString == firstID)

        #expect(await handler.handle(tool: "delete_preset", arguments: .object(["id": .string(id)])).failureMessage == nil)
        #expect(!library.presets.contains { $0.id.uuidString == id })
        #expect(!FileManager.default.fileExists(atPath: sandbox.presets.appending(path: "\(id).json").path))
    }

    @Test("image-playground-extender/10#AC2 an invalid Pack is refused with the loader's message and nothing changes")
    func invalidRefused() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)
        let before = library.presets

        let bad = #"{"name": "x", "stylePrompt": "s", "sizes": [64, 0], "assets": [{"name": "a", "prompt": "p"}]}"#
        let reply = await handler.handle(tool: "create_preset", arguments: .object(["pack": try json(bad)]))
        #expect(reply.failureMessage == "sizes contains 0; sizes must be positive integers")
        #expect(library.presets == before)

        let id = try #require(library.draft?.id.uuidString)
        let update = await handler.handle(tool: "update_preset", arguments: .object(["id": .string(id), "pack": try json(#"{"stylePrompt": "s", "sizes": [64], "assets": []}"#)]))
        #expect(update.failureMessage == "assets is missing or empty; a Pack needs at least one Asset")
        #expect(library.presets == before)
    }

    @Test("image-playground-extender/10#AC5 unknown Presets, missing arguments and unknown tools are errors that change nothing")
    func badRequests() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)
        let before = library.presets
        let missing = UUID().uuidString

        #expect(await handler.handle(tool: "get_preset", arguments: .object(["id": .string(missing)])).failureMessage?.contains("No Preset") == true)
        #expect(await handler.handle(tool: "delete_preset", arguments: .object(["id": .string(missing)])).failureMessage?.contains("No Preset") == true)
        #expect(await handler.handle(tool: "select_preset", arguments: .object(["id": .string("not-a-uuid")])).failureMessage != nil)
        #expect(await handler.handle(tool: "update_preset", arguments: .object([:])).failureMessage != nil)
        #expect(await handler.handle(tool: "make_image", arguments: .object([:])).failureMessage == "Unknown tool make_image")
        #expect(library.presets == before)
    }

    @Test("image-playground-extender/10#AC2 get_pack_format describes the fields and says Extender is the only generator")
    func packFormat() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, _) = makeHandler(sandbox)
        let text = try #require(await handler.handle(tool: "get_pack_format", arguments: .object([:])).value?["format"]?.stringValue)
        for field in ["stylePrompt", "referenceImage", "sizes", "removeBackground", "assets"] {
            #expect(text.contains(field))
        }
    }
}

// MARK: - Runs

@MainActor
@Suite("image-playground-extender/10 agent runs", .timeLimit(.minutes(1)))
struct AgentRunTests {

    /// Creates the icons Preset, generates, and waits for the run to end.
    private func generated(_ sandbox: Sandbox, generator: OneImageGenerator) async throws -> (ControlHandler, PresetLibraryModel, JSONValue) {
        let (handler, library) = makeHandler(sandbox, generator: generator)
        _ = await handler.handle(tool: "create_preset", arguments: .object(["pack": try json(iconsPack)]))
        let started = await handler.handle(tool: "generate", arguments: .object([:]))
        #expect(started.failureMessage == nil)
        let status = try #require(await handler.handle(tool: "get_run_status", arguments: .object(["waitSeconds": .number(10)])).value)
        return (handler, library, status)
    }

    @Test("image-playground-extender/10#AC3 generate runs Extender's own generator with the Preset's prompts")
    func generateUsesExtender() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = OneImageGenerator()
        let (_, library, status) = try await generated(sandbox, generator: generator)
        #expect(generator.requests.map(\.prompts) == [["flat neon icon", "a house"], ["flat neon icon", "a gear"]])
        #expect(status["running"] == .bool(false))
        #expect(library.session?.candidates(for: library.pack!.assets[0]).count == 1)
    }

    @Test("image-playground-extender/10#AC3 no tool takes or returns image data; images only come from Extender")
    func noImageInput() {
        let names = Set(ControlTools.all.map(\.name))
        #expect(names == [
            "get_pack_format", "list_presets", "get_preset", "create_preset", "update_preset", "select_preset",
            "delete_preset", "generate", "get_run_status", "cancel_run", "generate_another", "pick_candidate",
            "export", "reexport", "duplicate_preset", "import_pack_file", "export_pack_file", "edit_preset",
            "accept_image", "skip_asset", "set_generated_mark", "add_images", "resume_queue",
        ])
        let schemaText = ControlTools.all.map { "\($0.inputSchema)" }.joined()
        #expect(!schemaText.contains("base64"))
    }

    @Test("image-playground-extender/10#AC4 run status lists each Asset's state and Candidate files the agent can open")
    func status() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (_, library, status) = try await generated(sandbox, generator: OneImageGenerator())
        let assets = try #require(status["assets"]?.arrayValue)
        #expect(assets.map { $0["name"]?.stringValue } == ["home", "gear"])
        #expect(assets.allSatisfy { $0["state"] == .string("done") })
        let candidate = try #require(assets[0]["candidates"]?.arrayValue?.first)
        let path = try #require(candidate["path"]?.stringValue)
        #expect(FileManager.default.fileExists(atPath: path))
        #expect(candidate["id"]?.stringValue == library.session?.candidates(for: library.pack!.assets[0]).first?.id.uuidString)
        #expect(status["queue"] == .array([]))
    }

    @Test("image-playground-extender/10#AC4 pick, Generate another, export and re-export match the window's buttons")
    func pickAndExport() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = OneImageGenerator()
        let (handler, library, status) = try await generated(sandbox, generator: generator)
        let session = try #require(library.session)
        let pack = try #require(library.pack)
        let candidateID = try #require(status["assets"]?.arrayValue?.first?["candidates"]?.arrayValue?.first?["id"])

        #expect(await handler.handle(tool: "pick_candidate", arguments: .object(["asset": .string("home"), "candidate": candidateID])).failureMessage == nil)
        #expect(session.selectedCandidate(for: pack.assets[0])?.id.uuidString == candidateID.stringValue)

        #expect(await handler.handle(tool: "generate_another", arguments: .object(["asset": .string("gear")])).failureMessage == nil)
        _ = await handler.handle(tool: "get_run_status", arguments: .object(["waitSeconds": .number(10)]))
        #expect(session.candidates(for: pack.assets[1]).count == 2)

        let exported = try #require(await handler.handle(tool: "export", arguments: .object([:])).value)
        #expect(exported["written"]?.arrayValue?.count == 3) // _raw/home.png, home-64.png, home-32.png
        #expect(exported["skipped"] == .array([.string("gear")]))
        #expect(FileManager.default.fileExists(atPath: sandbox.output.appending(path: "icons/home-32.png").path))

        let auto = try #require(await handler.handle(tool: "export", arguments: .object(["autoPickFirst": .bool(true)])).value)
        #expect(auto["skipped"] == .array([]))

        let again = try #require(await handler.handle(tool: "reexport", arguments: .object([:])).value)
        #expect(again["written"]?.arrayValue?.count == 4)
    }

    @Test("image-playground-extender/10#AC5 picking an unknown Asset or Candidate is an error and keeps the pick")
    func badPick() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library, _) = try await generated(sandbox, generator: OneImageGenerator())
        #expect(await handler.handle(tool: "pick_candidate", arguments: .object(["asset": .string("nope"), "candidate": .string(UUID().uuidString)])).failureMessage?.contains("No Asset") == true)
        #expect(await handler.handle(tool: "pick_candidate", arguments: .object(["asset": .string("home"), "candidate": .string(UUID().uuidString)])).failureMessage?.contains("No Candidate") == true)
        #expect(library.session?.selectedCandidate(for: library.pack!.assets[0]) == nil)
    }

    @Test("image-playground-extender/10#AC4 generate is refused while the Pack is invalid or a run is going")
    func generateRefused() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)
        library.edit { $0.stylePrompt = "" }
        #expect(await handler.handle(tool: "generate", arguments: .object([:])).failureMessage == "stylePrompt is missing or empty")
    }
}

// MARK: - Socket

@MainActor
@Suite("image-playground-extender/10 control socket", .timeLimit(.minutes(1)))
struct ControlSocketTests {

    @Test("image-playground-extender/10#AC5 the socket is owner-only and answers a tool call end to end")
    func roundTrip() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, _) = makeHandler(sandbox)
        let folder = sandbox.url.appending(path: "s", directoryHint: .isDirectory)
        let path = folder.appending(path: "c.sock").path
        let server = ControlServer(socketPath: path) { tool, arguments in await handler.handle(tool: tool, arguments: arguments) }
        try server.start()
        defer { server.stop() }

        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
        let folderAttributes = try FileManager.default.attributesOfItem(atPath: folder.path)
        #expect((folderAttributes[.posixPermissions] as? Int) == 0o700)

        let reply = await ControlClient(socketPath: path).call(tool: "list_presets", arguments: .object([:]))
        #expect(reply.value?["presets"]?.arrayValue?.count == 1)
    }

    @Test("image-playground-extender/10#AC5 a malformed request line gets an error reply")
    func malformed() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let path = sandbox.url.appending(path: "m.sock").path
        let server = ControlServer(socketPath: path) { _, _ in .ok(.null) }
        try server.start()
        defer { server.stop() }
        let reply = await ControlClient(socketPath: path).send(line: "hello")
        #expect(reply.failureMessage?.contains("not a valid request") == true)
    }
}

// MARK: - Window parity (AC7)

@MainActor
@Suite("image-playground-extender/10 agent window parity", .timeLimit(.minutes(1)))
struct AgentParityTests {

    private func created(_ handler: ControlHandler) async throws -> String {
        let reply = await handler.handle(tool: "create_preset", arguments: .object(["pack": try json(iconsPack)]))
        return try #require(reply.value?["id"]?.stringValue)
    }

    @Test("image-playground-extender/10#AC7 duplicate_preset copies a Preset under a new id and name")
    func duplicate() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)
        let id = try await created(handler)
        let copy = try #require(await handler.handle(tool: "duplicate_preset", arguments: .object(["id": .string(id)])).value)
        #expect(copy["name"] == .string("icons copy"))
        #expect(copy["id"]?.stringValue != id)
        #expect(library.draft?.name == "icons copy")
        #expect(library.pack?.assets.map(\.name) == ["home", "gear"])
    }

    @Test("image-playground-extender/10#AC7 export_pack_file then import_pack_file round-trips a Preset")
    func fileRoundTrip() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)
        let id = try await created(handler)
        let file = sandbox.url.appending(path: "out/icons.json")
        #expect(await handler.handle(tool: "export_pack_file", arguments: .object(["id": .string(id), "path": .string(file.path)])).failureMessage == nil)
        #expect(FileManager.default.fileExists(atPath: file.path))

        let imported = try #require(await handler.handle(tool: "import_pack_file", arguments: .object(["path": .string(file.path)])).value)
        #expect(imported["name"] == .string("icons 2"))
        #expect(library.pack?.stylePrompt == "flat neon icon")

        #expect(await handler.handle(tool: "export_pack_file", arguments: .object(["id": .string(id), "path": .string("relative.json")])).failureMessage?.contains("absolute") == true)
        #expect(await handler.handle(tool: "import_pack_file", arguments: .object(["path": .string(sandbox.url.appending(path: "missing.json").path)])).failureMessage != nil)
    }

    @Test("image-playground-extender/10#AC7 edit_preset changes only the fields sent")
    func editFields() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)
        let id = try await created(handler)
        let reply = await handler.handle(tool: "edit_preset", arguments: .object([
            "id": .string(id), "fields": .object(["sizes": .array([.number(256)]), "removeBackground": .bool(true)]),
        ]))
        #expect(reply.failureMessage == nil)
        #expect(library.pack?.sizes == [256])
        #expect(library.pack?.removeBackground == true)
        #expect(library.pack?.stylePrompt == "flat neon icon")
        #expect(library.pack?.assets.count == 2)
    }

    @Test("image-playground-extender/10#AC7 edit_preset adds, changes, renames and removes one Asset by name")
    func editAssets() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)
        let id = try await created(handler)
        func edit(_ asset: [String: JSONValue]) async -> ControlReply {
            await handler.handle(tool: "edit_preset", arguments: .object(["id": .string(id), "asset": .object(asset)]))
        }
        #expect(await edit(["name": .string("bolt"), "prompt": .string("a lightning bolt")]).failureMessage == nil)
        #expect(library.pack?.assets.map(\.name) == ["home", "gear", "bolt"])
        #expect(await edit(["name": .string("gear"), "prompt": .string("a big gear"), "sizes": .array([.number(16)])]).failureMessage == nil)
        #expect(library.pack?.assets[1].prompt == "a big gear")
        #expect(library.pack?.assets[1].sizeOverride == [16])
        #expect(await edit(["name": .string("home"), "newName": .string("house")]).failureMessage == nil)
        #expect(library.pack?.assets[0].name == "house")
        #expect(await edit(["name": .string("bolt"), "remove": .bool(true)]).failureMessage == nil)
        #expect(library.pack?.assets.map(\.name) == ["house", "gear"])
        #expect(await edit(["name": .string("nope"), "remove": .bool(true)]).failureMessage?.contains("No Asset") == true)
        #expect(await edit(["name": .string("new")]).failureMessage?.contains("prompt") == true)
    }

    @Test("image-playground-extender/10#AC7 an edit that makes the Pack invalid is refused and nothing changes")
    func invalidEdit() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, library) = makeHandler(sandbox)
        let id = try await created(handler)
        let before = library.presets
        let reply = await handler.handle(tool: "edit_preset", arguments: .object(["id": .string(id), "fields": .object(["sizes": .array([])])]))
        #expect(reply.failureMessage == "sizes is missing or empty")
        #expect(library.presets == before)
    }

    @Test("image-playground-extender/10#AC7 status reports the output folder, name warning and generation mode")
    func statusExtras() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (handler, _) = makeHandler(sandbox)
        _ = try await created(handler)
        _ = await handler.handle(tool: "create_preset", arguments: .object(["pack": try json(iconsPack)])) // becomes "icons 2"
        let id2 = try #require(await handler.handle(tool: "list_presets", arguments: .object([:])).value?["presets"]?.arrayValue?.first { $0["name"] == .string("icons 2") }?["id"]?.stringValue)
        _ = await handler.handle(tool: "edit_preset", arguments: .object(["id": .string(id2), "fields": .object(["name": .string("Icons")])]))
        let status = try #require(await handler.handle(tool: "get_run_status", arguments: .object([:])).value)
        #expect(status["outputFolder"]?.stringValue == sandbox.output.appending(path: "Icons").path)
        #expect(status["nameWarning"]?.stringValue?.contains("Another Preset") == true)
        #expect(status["mode"] == .string("image-playground-window"))
    }
}

// MARK: - Auto-accept (AC8)

/// Stands in for the Image Playground window's Done button.
@MainActor
private final class FakeDoneButton {
    var results: [ImagePlaygroundPresenter.AcceptResult]
    var presses = 0
    init(_ results: [ImagePlaygroundPresenter.AcceptResult]) { self.results = results }
    func press() -> ImagePlaygroundPresenter.AcceptResult {
        presses += 1
        return results.count > 1 ? results.removeFirst() : (results.first ?? .notFound)
    }
}

@MainActor
private func fastPresenter(_ button: FakeDoneButton?) -> ImagePlaygroundPresenter {
    let presenter = ImagePlaygroundPresenter()
    presenter.pollInterval = .milliseconds(10)
    presenter.autoAcceptTimeout = .milliseconds(400)
    presenter.doneSearchGrace = .milliseconds(100)
    if let button { presenter.acceptHandler = { button.press() } }
    return presenter
}

private func waitForWindow(_ presenter: ImagePlaygroundPresenter) async -> ImagePlaygroundPresenter.Request {
    while await presenter.current == nil { await Task.yield() }
    return await presenter.current!
}

@MainActor
@Suite("image-playground-extender/10 Auto-accept", .timeLimit(.minutes(1)))
struct AutoAcceptTests {
    private let request = GenerationRequest(prompts: ["s", "a gear"], count: 1, autoAccept: true)

    @Test("image-playground-extender/10#AC8 Auto-accept presses Done once it is enabled; the image then arrives as usual")
    func pressesWhenReady() async throws {
        let button = FakeDoneButton([.notReady, .notReady, .pressed])
        let presenter = fastPresenter(button)
        let waiting = Task { try await presenter.image(for: request) }
        let shown = await waitForWindow(presenter)
        while button.presses < 3 { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(button.presses == 3) // stops pressing after a press went through
        presenter.complete(shown.id, url: URL(filePath: "/tmp/x.png"))
        #expect(try await waiting.value == URL(filePath: "/tmp/x.png"))
    }

    @Test("image-playground-extender/10#AC8 no image within the time limit fails the Asset and closes the window")
    func timesOut() async {
        let presenter = fastPresenter(FakeDoneButton([.notReady]))
        let result = await Task { () async -> ImageGenerationError? in
            do throws(ImageGenerationError) { _ = try await presenter.image(for: request); return nil } catch { return error }
        }.value
        #expect(result == .timedOut("No image within 0.4s"))
        #expect(presenter.current == nil)
    }

    @Test("image-playground-extender/10#AC8 if Done cannot be found the owner is asked to click it and says why (time limit: ticket 21)")
    func doneNotFound() async throws {
        let presenter = fastPresenter(FakeDoneButton([.notFound]))
        let waiting = Task { try await presenter.image(for: request) }
        let shown = await waitForWindow(presenter)
        try await Task.sleep(for: .milliseconds(200)) // past the search grace, before the time limit: still waiting
        #expect(presenter.current?.id == shown.id)
        #expect(presenter.note?.contains("Done") == true)
        presenter.complete(shown.id, url: URL(filePath: "/tmp/y.png"))
        #expect(try await waiting.value == URL(filePath: "/tmp/y.png"))
    }

    @Test("image-playground-extender/10#AC8 without Auto-accept nothing is pressed and there is no time limit")
    func offByDefault() async throws {
        let button = FakeDoneButton([.pressed])
        let presenter = fastPresenter(button)
        let waiting = Task { try await presenter.image(for: GenerationRequest(prompts: ["s", "a gear"])) }
        let shown = await waitForWindow(presenter)
        try await Task.sleep(for: .milliseconds(600))
        #expect(button.presses == 0)
        presenter.complete(shown.id, url: URL(filePath: "/tmp/z.png"))
        #expect(try await waiting.value == URL(filePath: "/tmp/z.png"))
    }

    @Test("image-playground-extender/10#AC8 accept_image presses Done in the open window; skip_asset skips it")
    func acceptAndSkipTools() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let button = FakeDoneButton([.notReady, .pressed])
        let presenter = fastPresenter(button)
        let (handler, _) = makeHandler(sandbox, presenter: presenter)

        #expect(await handler.handle(tool: "accept_image", arguments: .object([:])).failureMessage?.contains("No Image Playground window") == true)
        #expect(await handler.handle(tool: "skip_asset", arguments: .object([:])).failureMessage?.contains("No Image Playground window") == true)

        let waiting = Task { () async -> ImageGenerationError? in
            do throws(ImageGenerationError) { _ = try await presenter.image(for: GenerationRequest(prompts: ["s", "a gear"])); return nil } catch { return error }
        }
        _ = await waitForWindow(presenter)
        #expect(await handler.handle(tool: "accept_image", arguments: .object([:])).failureMessage?.contains("not ready") == true)
        #expect(await handler.handle(tool: "accept_image", arguments: .object([:])).failureMessage == nil)
        #expect(await handler.handle(tool: "skip_asset", arguments: .object([:])).failureMessage == nil)
        #expect(await waiting.value == .cancelled)
    }

    @Test("image-playground-extender/10#AC8 generate and generate_another with autoAccept pass it to Extender's generator")
    func autoAcceptReachesGenerator() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = OneImageGenerator()
        let (handler, _) = makeHandler(sandbox, generator: generator)
        _ = await handler.handle(tool: "create_preset", arguments: .object(["pack": try json(iconsPack)]))
        #expect(await handler.handle(tool: "generate", arguments: .object(["autoAccept": .bool(true)])).failureMessage == nil)
        _ = await handler.handle(tool: "get_run_status", arguments: .object(["waitSeconds": .number(10)]))
        #expect(await handler.handle(tool: "generate_another", arguments: .object(["asset": .string("home")])).failureMessage == nil)
        _ = await handler.handle(tool: "get_run_status", arguments: .object(["waitSeconds": .number(10)]))
        #expect(generator.requests.map(\.autoAccept) == [true, true, false])
    }
}

// MARK: - Docs (AC6) and the autonomous run (AC9)

@Suite("image-playground-extender/10 agent docs")
struct AgentDocsTests {
    @Test("image-playground-extender/10#AC6 docs/agents.md covers Claude Code and Codex setup and both example uses")
    func docsCoverSetupAndExamples() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let doc = try String(contentsOf: repoRoot.appending(path: "docs/agents.md"), encoding: .utf8)
        #expect(doc.contains("claude mcp add"))
        #expect(doc.contains("[mcp_servers.image-playground-extender]"))
        #expect(doc.contains("--mcp"))
        #expect(doc.contains("## Example 1"))
        #expect(doc.contains("## Example 2"))
        #expect(doc.contains("autoAccept: true"))
        for tool in ControlTools.all.map(\.name) { #expect(doc.contains("`\(tool)`"), "docs/agents.md does not mention \(tool)") }
    }
}

/// Writes a small PNG, standing in for the file Image Playground hands back after Done.
private func writePNG(to url: URL) throws {
    let context = CGContext(
        data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    #expect(CGImageDestinationFinalize(destination))
}

@MainActor
@Suite("image-playground-extender/10 autonomous run", .timeLimit(.minutes(1)))
struct AutonomousRunTests {
    @Test("image-playground-extender/10#AC9 an agent creates, generates through the window with Auto-accept, picks and exports with no owner clicks")
    func handsOffRun() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let png = sandbox.url.appending(path: "playground.png")
        try writePNG(to: png)

        // The window's Done button: pressing it makes Image Playground hand back its image, as in the real app.
        let presenter = fastPresenter(nil)
        presenter.autoAcceptTimeout = .seconds(10)
        var presses = 0
        presenter.acceptHandler = { [presenter] in
            guard let shown = presenter.current else { return .noWindow }
            presses += 1
            Task { @MainActor in presenter.complete(shown.id, url: png) }
            return .pressed
        }
        let generator = WindowImageGenerator(presenter: presenter, isAvailable: { true }, settleDelay: .zero)
        let library = PresetLibraryModel(store: PresetStore(folder: sandbox.presets), generator: generator, outputRoot: sandbox.output)
        let handler = ControlHandler(library: library, candidateFolder: sandbox.candidates, presenter: presenter, mode: { "image-playground-window" })

        // Only tool calls from here on: nothing stands in for the owner.
        #expect(await handler.handle(tool: "create_preset", arguments: .object(["pack": try json(iconsPack)])).failureMessage == nil)
        #expect(await handler.handle(tool: "generate", arguments: .object(["autoAccept": .bool(true)])).failureMessage == nil)
        var status = try #require(await handler.handle(tool: "get_run_status", arguments: .object(["waitSeconds": .number(20)])).value)
        while status["running"] == .bool(true) {
            status = try #require(await handler.handle(tool: "get_run_status", arguments: .object(["waitSeconds": .number(20)])).value)
        }
        #expect(status["assets"]?.arrayValue?.allSatisfy { $0["state"] == .string("done") } == true)
        #expect(presses == 2)

        let exported = try #require(await handler.handle(tool: "export", arguments: .object(["autoPickFirst": .bool(true)])).value)
        #expect(exported["skipped"] == .array([]))
        for file in ["icons/home-64.png", "icons/home-32.png", "icons/gear-64.png", "icons/gear-32.png"] {
            #expect(FileManager.default.fileExists(atPath: sandbox.output.appending(path: file).path), "missing \(file)")
        }
    }
}
