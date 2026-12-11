import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

private func makeImage(red: CGFloat = 0.2) -> CGImage {
    let context = CGContext(
        data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: red, green: 0.6, blue: 0.9, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    return context.makeImage()!
}

/// Returns one small image per request and records the Asset prompts asked for.
private final class RecordingGenerator: ImageGenerating {
    private let recorded = Mutex<[String]>([])
    var prompts: [String] { recorded.withLock { $0 } }
    func reset() { recorded.withLock { $0 = [] } }
    func checkAvailability() async throws(ImageGenerationError) {}
    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        recorded.withLock { $0.append(request.prompts.last ?? "") }
        return [makeImage()]
    }
}

private func pack(_ assets: [(String, String)], name: String = "icons") -> Pack {
    Pack(
        name: name, stylePrompt: "plush icon", referenceImageURL: nil, sizes: [64], removeBackground: false,
        assets: assets.map { Asset(name: $0.0, prompt: $0.1, sizeOverride: nil) },
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000017")!
    )
}

private let three = [("home", "a house"), ("gear", "a gear"), ("bolt", "a bolt")]

private struct Sandbox {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ipe-17-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
    func folder(_ name: String) throws -> URL {
        let folder = url.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    @discardableResult
    func writeImage(_ name: String, in folder: URL, ext: String = "png") throws -> URL {
        let file = folder.appending(path: "\(name).\(ext)")
        try PNGWriter.write(makeImage(), to: file)
        return file
    }
}

@MainActor
@Suite("image-playground-extender/17 Generated check mark and earlier images", .timeLimit(.minutes(1)))
struct GeneratedMarkTests {

    // MARK: AC1 the mark

    @Test("image-playground-extender/17#AC1 an Asset is checked when it has an image; clicking turns the mark off and on")
    func toggle() async {
        let session = PackSession(pack: pack(three), generator: RecordingGenerator())
        let home = session.pack.assets[0]
        #expect(!session.isChecked(home))
        session.setChecked(true, for: home)
        #expect(session.isChecked(home))
        session.setChecked(false, for: home)
        #expect(!session.isChecked(home))

        await session.run()
        #expect(session.pack.assets.allSatisfy { session.isChecked($0) })
        session.setChecked(false, for: home)
        #expect(!session.isChecked(home))
        #expect(session.isChecked(session.pack.assets[1]))
    }

    // MARK: AC2 Generate skips checked Assets

    @Test("image-playground-extender/17#AC2 Generate makes only the unchecked Assets and keeps the checked ones' images")
    func skipsChecked() async throws {
        let generator = RecordingGenerator()
        let session = PackSession(pack: pack(three), generator: generator)
        let home = session.pack.assets[0]
        let bolt = session.pack.assets[2]
        session.setChecked(true, for: home)
        session.setChecked(true, for: bolt)
        #expect(session.assetsToGenerate.map(\.name) == ["gear"])
        await session.run()
        #expect(generator.prompts == ["a gear"])
        #expect(session.candidates(for: home).isEmpty)
    }

    @Test("image-playground-extender/17#AC2 an unchecked Asset that has an image is made again, and is checked again afterwards")
    func uncheckedWithImageIsRemade() async throws {
        let generator = RecordingGenerator()
        let session = PackSession(pack: pack(three), generator: generator)
        await session.run()
        let gear = session.pack.assets[1]
        let before = session.candidates(for: gear)
        session.setChecked(false, for: gear)
        #expect(session.assetsToGenerate.map(\.name) == ["gear"])
        generator.reset()
        await session.run()
        #expect(generator.prompts == ["a gear"])
        #expect(session.candidates(for: gear) != before)
        #expect(session.isChecked(gear))
    }

    @Test("image-playground-extender/17#AC2 when every Asset is checked Generate does nothing and says so; Regenerate all ignores the marks")
    func allChecked() async {
        let generator = RecordingGenerator()
        let session = PackSession(pack: pack(three), generator: generator)
        await session.run()
        generator.reset()
        #expect(session.assetsToGenerate.isEmpty)
        await session.run()
        #expect(generator.prompts.isEmpty)
        #expect(session.message?.contains("Regenerate all") == true)

        await session.run(all: true)
        #expect(generator.prompts == ["a house", "a gear", "a bolt"])
    }

    @Test("image-playground-extender/17#AC2 the Generate button counts the unchecked Assets")
    func buttonTitle() async {
        let session = PackSession(pack: pack(three), generator: RecordingGenerator())
        #expect(RunView(session: session).generateTitle == "Generate")
        session.setChecked(true, for: session.pack.assets[0])
        #expect(RunView(session: session).generateTitle == "Generate 2 missing")
        session.setChecked(true, for: session.pack.assets[1])
        session.setChecked(true, for: session.pack.assets[2])
        #expect(RunView(session: session).generateTitle == "All marked generated")
        _ = RunView(session: session).body
    }

    // MARK: AC3 automatic and kept marks

    @Test("image-playground-extender/17#AC3 a manual mark is saved per Preset and is there after the app restarts")
    func marksSurviveRestart() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let file = sandbox.url.appending(path: "marks.json")
        let first = PackSession(pack: pack(three), generator: RecordingGenerator(), marksFile: file)
        first.setChecked(true, for: first.pack.assets[0])
        await first.run()
        first.setChecked(false, for: first.pack.assets[2])

        let second = PackSession(pack: pack(three), generator: RecordingGenerator(), marksFile: file)
        #expect(second.isChecked(second.pack.assets[0]))
        #expect(!second.isChecked(second.pack.assets[2]))
        #expect(second.assetsToGenerate.map(\.name) == ["gear", "bolt"])
    }

    @Test("image-playground-extender/17#AC3 opening a Pack reads _raw/ of its output folder: those Assets get their image and a mark")
    func readsEarlierExport() throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let raw = try sandbox.folder("Output/icons/_raw")
        try sandbox.writeImage("home", in: raw)
        try sandbox.writeImage("bolt", in: raw)
        let generator = RecordingGenerator()
        let session = PackSession(
            pack: pack(three), generator: generator, outputRoot: sandbox.url.appending(path: "Output")
        )
        let loaded = session.loadEarlierExports()

        #expect(loaded == ["home", "bolt"])
        let home = session.pack.assets[0]
        #expect(session.candidates(for: home).count == 1)
        #expect(session.isChecked(home))
        #expect(session.isChecked(session.pack.assets[2]))
        #expect(!session.isChecked(session.pack.assets[1]))
        #expect(session.assetsToGenerate.map(\.name) == ["gear"])
    }

    @Test("image-playground-extender/17#AC3 an Asset the owner turned off is not filled from _raw/, and one that already has images keeps them")
    func earlierExportRespectsChoices() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let raw = try sandbox.folder("Output/icons/_raw")
        try sandbox.writeImage("home", in: raw)
        try sandbox.writeImage("gear", in: raw)
        let file = sandbox.url.appending(path: "marks.json")
        let session = PackSession(
            pack: pack(three), generator: RecordingGenerator(), outputRoot: sandbox.url.appending(path: "Output"), marksFile: file
        )
        session.setChecked(false, for: session.pack.assets[0])
        await session.run()
        let gearBefore = session.candidates(for: session.pack.assets[1])
        #expect(session.loadEarlierExports().isEmpty)
        #expect(session.candidates(for: session.pack.assets[1]) == gearBefore)
    }

    @Test("image-playground-extender/17#AC3 an earlier export exports again without moving the same Raw image to .previous")
    func exportKeepsEarlierRaw() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let output = sandbox.url.appending(path: "Output")
        let exporter = PackExporter(processing: PassThrough())
        let first = PackSession(pack: pack(three), generator: RecordingGenerator(), outputRoot: output, exporter: exporter)
        first.autoPickFirst = true
        await first.run()
        await first.export()
        #expect(first.exportError == nil)

        let second = PackSession(pack: pack(three), generator: RecordingGenerator(), outputRoot: output, exporter: exporter)
        #expect(second.loadEarlierExports().count == 3)
        second.autoPickFirst = true
        await second.export()
        #expect(second.exportError == nil)
        #expect(second.exportResult?.failures.isEmpty == true)
        let previous = PackExporter.folder(for: second.pack, in: output).appending(path: "_raw/.previous")
        #expect(!FileManager.default.fileExists(atPath: previous.path))
    }

    // MARK: AC4 add images

    @Test("image-playground-extender/17#AC4 Add images from a folder: each file named after an Asset becomes its Candidate and mark; others are listed")
    func addFromFolder() throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let folder = try sandbox.folder("old")
        try sandbox.writeImage("home", in: folder)
        try sandbox.writeImage("gear-256", in: folder)
        try sandbox.writeImage("mystery", in: folder)
        try sandbox.writeImage("bolt", in: folder, ext: "jpeg")
        try "not an image".write(to: folder.appending(path: "notes.txt"), atomically: true, encoding: .utf8)
        let session = PackSession(pack: pack(three), generator: RecordingGenerator())

        let result = session.addImages(from: [folder])

        #expect(Set(result.added) == ["home", "gear", "bolt"])
        #expect(result.notAdded.sorted() == ["mystery.png", "notes.txt"])
        for asset in session.pack.assets {
            #expect(session.candidates(for: asset).count == 1)
            #expect(session.isChecked(asset))
            #expect(session.selectedCandidate(for: asset) != nil)
        }
        #expect(session.assetsToGenerate.isEmpty)
    }

    @Test("image-playground-extender/17#AC4 Add images takes files too, prefers the Raw name over a sized one, and adds to an Asset that has images")
    func addFiles() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let folder = try sandbox.folder("old")
        let sized = try sandbox.writeImage("home-64", in: folder)
        let raw = try sandbox.writeImage("home", in: folder)
        let session = PackSession(pack: pack(three), generator: RecordingGenerator())
        let result = session.addImages(from: [sized, raw])
        #expect(result.added == ["home"])
        #expect(session.candidates(for: session.pack.assets[0]).count == 1)

        await session.run()   // fills gear and bolt only: home is checked
        let again = session.addImages(from: [raw])
        #expect(again.added == ["home"])
        #expect(session.candidates(for: session.pack.assets[0]).count == 2)
        #expect(session.selectedCandidate(for: session.pack.assets[0]) != nil)
    }

    @Test("image-playground-extender/17#AC4 Add images never writes to _raw/ before Export")
    func addDoesNotWrite() throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let folder = try sandbox.folder("old")
        try sandbox.writeImage("home", in: folder)
        let output = sandbox.url.appending(path: "Output")
        let session = PackSession(pack: pack(three), generator: RecordingGenerator(), outputRoot: output)
        _ = session.addImages(from: [folder])
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }

    // MARK: AC5 prompt edits

    @Test("image-playground-extender/17#AC5 re-prompting clears an automatic mark but keeps one the owner set")
    func rePrompt() async {
        let generator = RecordingGenerator()
        let session = PackSession(pack: pack(three), generator: generator)
        await session.run()
        session.setChecked(true, for: session.pack.assets[0])   // owner sets it on an Asset that is checked anyway
        session.update(pack: pack([("home", "a cottage"), ("gear", "a cog wheel"), ("bolt", "a bolt")]))
        #expect(session.isChecked(session.pack.assets[0]))       // manual: kept, though its images are gone
        #expect(session.candidates(for: session.pack.assets[0]).isEmpty)
        #expect(!session.isChecked(session.pack.assets[1]))      // automatic: cleared
        #expect(session.isChecked(session.pack.assets[2]))
        #expect(session.assetsToGenerate.map(\.name) == ["gear"])
    }

    @Test("image-playground-extender/17#AC5 an Asset with a mark and no image is skipped by Export, which says so")
    func markedWithoutImageIsSkipped() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let session = PackSession(
            pack: pack(three), generator: RecordingGenerator(), outputRoot: sandbox.url, exporter: PackExporter(processing: PassThrough())
        )
        session.setChecked(true, for: session.pack.assets[0])
        session.autoPickFirst = true
        await session.run()
        await session.export()
        #expect(session.exportResult?.skipped == ["home"])
        #expect(session.exportResult?.failures.isEmpty == true)
    }
}

// MARK: - AC6 over MCP

@MainActor
@Suite("image-playground-extender/17 marks and images over MCP", .timeLimit(.minutes(1)))
struct GeneratedMarkAgentTests {
    private func handler(_ sandbox: Sandbox, _ generator: RecordingGenerator) throws -> (ControlHandler, PresetLibraryModel) {
        let library = PresetLibraryModel(
            store: PresetStore(folder: sandbox.url.appending(path: "Presets")), generator: generator,
            outputRoot: sandbox.url.appending(path: "Output")
        )
        return (ControlHandler(library: library, candidateFolder: sandbox.url.appending(path: "Candidates"), presenter: nil, mode: { "test" }), library)
    }

    private func call(_ handler: ControlHandler, _ tool: String, _ arguments: [String: JSONValue] = [:]) async -> ControlReply {
        await handler.handle(tool: tool, arguments: .object(arguments))
    }

    private func created(_ handler: ControlHandler) async throws {
        let pack: JSONValue = .object([
            "name": .string("icons"), "stylePrompt": .string("plush icon"), "sizes": .array([.number(64)]),
            "assets": .array(three.map { .object(["name": .string($0.0), "prompt": .string($0.1)]) }),
        ])
        _ = try #require(await call(handler, "create_preset", ["pack": pack]).value?["id"]?.stringValue)
    }

    private func assets(_ handler: ControlHandler) async -> [JSONValue] {
        if case .array(let items)? = await call(handler, "get_run_status").value?["assets"] { return items }
        return []
    }

    @Test("image-playground-extender/17#AC6 set_generated_mark marks an Asset, get_run_status reports it and generate skips it")
    func markAndGenerate() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = RecordingGenerator()
        let (handler, _) = try handler(sandbox, generator)
        try await created(handler)
        let set = await call(handler, "set_generated_mark", ["asset": .string("home"), "checked": .bool(true)])
        #expect(set.value?["checked"] == .bool(true))
        let before = await assets(handler)
        #expect(before.map { $0["checked"] } == [.bool(true), .bool(false), .bool(false)])

        let reply = await call(handler, "generate")
        #expect(reply.value?["assets"] == .array([.string("gear"), .string("bolt")]))
        _ = await call(handler, "get_run_status", ["waitSeconds": .number(10)])
        #expect(generator.prompts == ["a gear", "a bolt"])
        #expect(await assets(handler).map { $0["checked"] } == [.bool(true), .bool(true), .bool(true)])
    }

    @Test("image-playground-extender/17#AC6 generate is refused when every Asset is marked, and all true still works")
    func refusedWhenAllMarked() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = RecordingGenerator()
        let (handler, _) = try handler(sandbox, generator)
        try await created(handler)
        for name in ["home", "gear", "bolt"] {
            _ = await call(handler, "set_generated_mark", ["asset": .string(name), "checked": .bool(true)])
        }
        let refused = await call(handler, "generate")
        guard case .failure(let reason) = refused else { Issue.record("generate should be refused"); return }
        #expect(reason.contains("marked generated"))
        let all = await call(handler, "generate", ["all": .bool(true)])
        #expect(all.value?["assets"] == .array([.string("home"), .string("gear"), .string("bolt")]))
        _ = await call(handler, "get_run_status", ["waitSeconds": .number(10)])
    }

    @Test("image-playground-extender/17#AC6 add_images adds earlier files, marks the Assets and lists what matched nothing")
    func addImagesTool() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let folder = try sandbox.folder("old")
        try sandbox.writeImage("home", in: folder)
        try sandbox.writeImage("unknown", in: folder)
        let generator = RecordingGenerator()
        let (handler, _) = try handler(sandbox, generator)
        try await created(handler)

        let result = await call(handler, "add_images", ["paths": .array([.string(folder.path)])])
        #expect(result.value?["added"] == .array([.string("home")]))
        #expect(result.value?["notAdded"] == .array([.string("unknown.png")]))
        let reply = await call(handler, "generate")
        #expect(reply.value?["assets"] == .array([.string("gear"), .string("bolt")]))
        _ = await call(handler, "get_run_status", ["waitSeconds": .number(10)])
        #expect(generator.prompts == ["a gear", "a bolt"])

        let relative = await call(handler, "add_images", ["paths": .array([.string("old")])])
        if case .ok = relative { Issue.record("a relative path should be refused") }
    }

    @Test("image-playground-extender/17#AC6 the tools are listed and documented")
    func toolsAndDocs() throws {
        let names = ControlTools.all.map(\.name)
        #expect(names.contains("set_generated_mark") && names.contains("add_images"))
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let agents = try String(contentsOf: root.appending(path: "docs/agents.md"), encoding: .utf8)
        #expect(agents.contains("set_generated_mark") && agents.contains("add_images"))
        let guide = try String(contentsOf: root.appending(path: "docs/user-guide.md"), encoding: .utf8)
        #expect(guide.contains("Add images") && guide.contains("check mark"))
    }
}

/// Leaves the Raw image as it is, so a test does not depend on Vision.
private struct PassThrough: RawProcessing {
    func process(_ raw: CGImage, asset: Asset, pack: Pack) async throws -> ProcessedRaw { ProcessedRaw(image: raw) }
}
