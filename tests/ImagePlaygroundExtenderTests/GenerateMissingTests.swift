import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

/// Returns one small image per request, records the Asset prompts asked for, and fails the prompts in `failing`.
private final class RecordingGenerator: ImageGenerating {
    private let recorded = Mutex<[String]>([])
    private let failing: Set<String>
    init(failing: Set<String> = []) { self.failing = failing }
    var prompts: [String] { recorded.withLock { $0 } }
    func reset() { recorded.withLock { $0 = [] } }
    func checkAvailability() async throws(ImageGenerationError) {}
    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        let prompt = request.prompts.last ?? ""
        recorded.withLock { $0.append(prompt) }
        if failing.contains(prompt) { throw .failed("refused") }
        let context = CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return [context.makeImage()!]
    }
}

private func pack(_ assets: [(String, String)]) -> Pack {
    Pack(
        name: "icons", stylePrompt: "plush icon", referenceImageURL: nil, sizes: [64], removeBackground: false,
        assets: assets.map { Asset(name: $0.0, prompt: $0.1, sizeOverride: nil) },
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000014")!
    )
}

private let three = [("home", "a house"), ("gear", "a gear"), ("bolt", "a bolt")]

@MainActor
@Suite("image-playground-extender/14 Generate makes only the missing Assets", .timeLimit(.minutes(1)))
struct GenerateMissingTests {

    @Test("image-playground-extender/14#AC1 after a re-prompt and a new Asset, Generate makes only those two and keeps the others' Candidates and pick")
    func makesOnlyMissing() async throws {
        let generator = RecordingGenerator()
        let session = PackSession(pack: pack(three), generator: generator)
        await session.run()
        let home = session.pack.assets[0]
        let homeCandidates = session.candidates(for: home)
        session.pick(try #require(homeCandidates.first), for: home)
        let bolt = session.pack.assets[2]
        let boltCandidates = session.candidates(for: bolt)

        session.update(pack: pack([("home", "a house"), ("gear", "a cog wheel"), ("bolt", "a bolt"), ("star", "a star")]))
        #expect(session.assetsToGenerate.map(\.name) == ["gear", "star"])
        generator.reset()
        await session.run()

        #expect(generator.prompts == ["a cog wheel", "a star"])
        #expect(session.candidates(for: home) == homeCandidates)
        #expect(session.selectedCandidate(for: home) == homeCandidates.first)
        #expect(session.candidates(for: bolt) == boltCandidates)
        #expect(session.pack.assets.allSatisfy { session.candidates(for: $0).count == 1 })
    }

    @Test("image-playground-extender/14#AC1 a failed Asset is made again by the next Generate; the finished ones are not")
    func remakesFailed() async {
        let generator = RecordingGenerator(failing: ["a bolt"])
        let session = PackSession(pack: pack(three), generator: generator)
        await session.run()
        #expect(session.assetsToGenerate.map(\.name) == ["bolt"])
        generator.reset()
        await session.run()
        #expect(generator.prompts == ["a bolt"])
        #expect(session.candidates(for: session.pack.assets[0]).count == 1)
    }

    @Test("image-playground-extender/14#AC2 Regenerate all remakes every Asset that has Candidates and clears the picks (plain Generate does nothing then: ticket 17)")
    func remakesAllWhenNothingMissing() async throws {
        let generator = RecordingGenerator()
        let session = PackSession(pack: pack(three), generator: generator)
        await session.run()
        let home = session.pack.assets[0]
        let before = session.candidates(for: home)
        session.pick(try #require(before.first), for: home)
        #expect(session.assetsToGenerate.isEmpty)
        generator.reset()
        await session.run(all: true)
        #expect(generator.prompts == ["a house", "a gear", "a bolt"])
        #expect(session.candidates(for: home) != before)
        #expect(session.selectedCandidate(for: home) == nil)
    }

    @Test("image-playground-extender/14#AC2 Regenerate all remakes every Asset even when some are missing")
    func regenerateAll() async {
        let generator = RecordingGenerator()
        let session = PackSession(pack: pack(three), generator: generator)
        await session.run()
        session.update(pack: pack([("home", "a house"), ("gear", "a cog wheel"), ("bolt", "a bolt")]))
        #expect(session.hasCandidates)
        generator.reset()
        await session.run(all: true)
        #expect(generator.prompts == ["a house", "a cog wheel", "a bolt"])
    }

    @Test("image-playground-extender/14#AC3 the window's Generate button says how many it will make when not all")
    func buttonTitle() async {
        let session = PackSession(pack: pack(three), generator: RecordingGenerator())
        #expect(RunView(session: session).generateTitle == "Generate")
        await session.run()
        #expect(RunView(session: session).generateTitle == "All marked generated")
        session.update(pack: pack([("home", "a house"), ("gear", "a cog wheel"), ("bolt", "a lightning bolt")]))
        #expect(RunView(session: session).generateTitle == "Generate 2 missing")
        _ = RunView(session: session).body
    }
}

// MARK: - Over MCP

private struct Sandbox {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ipe-14-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
}

@MainActor
@Suite("image-playground-extender/14 Generate over MCP", .timeLimit(.minutes(1)))
struct GenerateMissingAgentTests {
    private func handler(_ sandbox: Sandbox, _ generator: RecordingGenerator) -> (ControlHandler, PresetLibraryModel) {
        let library = PresetLibraryModel(
            store: PresetStore(folder: sandbox.url.appending(path: "Presets")), generator: generator,
            outputRoot: sandbox.url.appending(path: "Output")
        )
        return (ControlHandler(library: library, candidateFolder: sandbox.url.appending(path: "Candidates"), presenter: nil, mode: { "test" }), library)
    }

    private func call(_ handler: ControlHandler, _ tool: String, _ arguments: [String: JSONValue] = [:]) async -> ControlReply {
        await handler.handle(tool: tool, arguments: .object(arguments))
    }

    /// Creates the three-Asset Preset, generates it and waits for the run to end.
    private func generated(_ handler: ControlHandler) async throws -> String {
        let pack: JSONValue = .object([
            "name": .string("icons"), "stylePrompt": .string("plush icon"), "sizes": .array([.number(64)]),
            "assets": .array(three.map { .object(["name": .string($0.0), "prompt": .string($0.1)]) }),
        ])
        let id = try #require(await call(handler, "create_preset", ["pack": pack]).value?["id"]?.stringValue)
        _ = await call(handler, "generate")
        _ = await call(handler, "get_run_status", ["waitSeconds": .number(10)])
        return id
    }

    @Test("image-playground-extender/14#AC1 generate after edit_preset makes only the re-prompted Asset and lists it")
    func generateListsMissing() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = RecordingGenerator()
        let (handler, _) = handler(sandbox, generator)
        let id = try await generated(handler)
        _ = await call(handler, "edit_preset", ["id": .string(id), "asset": .object(["name": .string("gear"), "prompt": .string("a cog wheel")])])
        generator.reset()

        let reply = await call(handler, "generate")
        #expect(reply.value?["assets"] == .array([.string("gear")]))
        _ = await call(handler, "get_run_status", ["waitSeconds": .number(10)])
        #expect(generator.prompts == ["a cog wheel"])
    }

    @Test("image-playground-extender/14#AC2 generate with all true remakes every Asset")
    func generateAll() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = RecordingGenerator()
        let (handler, _) = handler(sandbox, generator)
        let id = try await generated(handler)
        _ = await call(handler, "edit_preset", ["id": .string(id), "asset": .object(["name": .string("gear"), "prompt": .string("a cog wheel")])])
        generator.reset()

        let reply = await call(handler, "generate", ["all": .bool(true)])
        #expect(reply.value?["assets"] == .array([.string("home"), .string("gear"), .string("bolt")]))
        _ = await call(handler, "get_run_status", ["waitSeconds": .number(10)])
        #expect(generator.prompts == ["a house", "a cog wheel", "a bolt"])
    }

    @Test("image-playground-extender/14#AC3 the generate tool says what it makes and offers all")
    func toolDescription() throws {
        let tool = try #require(ControlTools.all.first { $0.name == "generate" })
        #expect(tool.description.contains("not marked generated"))
        #expect(tool.inputSchema["properties"]?["all"] != nil)
    }

    @Test("image-playground-extender/14#AC4 generate_another on an Asset with no images yet points to generate")
    func anotherPointsToGenerate() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = RecordingGenerator()
        let (handler, _) = handler(sandbox, generator)
        let id = try await generated(handler)
        _ = await call(handler, "edit_preset", ["id": .string(id), "asset": .object(["name": .string("gear"), "prompt": .string("a cog wheel")])])

        let reply = await call(handler, "generate_another", ["asset": .string("gear")])
        #expect(reply.failureMessage?.contains("Call generate") == true)
    }

    @Test("image-playground-extender/14#AC5 the agent and user guides explain what Generate makes and how to remake everything")
    func docs() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let agents = try String(contentsOf: root.appending(path: "docs/agents.md"), encoding: .utf8)
        let guide = try String(contentsOf: root.appending(path: "docs/user-guide.md"), encoding: .utf8)
        #expect(agents.contains("all: true"))
        #expect(agents.contains("not marked generated"))
        #expect(guide.contains("Regenerate all"))
        #expect(guide.contains("missing"))
    }
}
