import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

/// Records every request and returns `request.count` solid 256px images.
private final class RecordingGenerator: ImageGenerating {
    private let recorded = Mutex<[GenerationRequest]>([])
    var requests: [GenerationRequest] { recorded.withLock { $0 } }

    func checkAvailability() async throws(ImageGenerationError) {}

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        recorded.withLock { $0.append(request) }
        let context = CGContext(
            data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 0.5, green: 0.2, blue: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        return (0..<request.count).map { _ in context.makeImage()! }
    }
}

/// Passes the Raw image through and records the `removeBackground` flag of every Pack it saw.
private final class RecordingProcessing: RawProcessing {
    private let flags = Mutex<[Bool]>([])
    var removeBackgroundSeen: [Bool] { flags.withLock { $0 } }
    func process(_ raw: CGImage, asset: Asset, pack: Pack) async throws -> ProcessedRaw {
        flags.withLock { $0.append(pack.removeBackground) }
        return ProcessedRaw(image: raw)
    }
}

/// A presets folder and an output root under one temp folder; `remove()` deletes both.
private struct Sandbox {
    let url: URL
    var presets: URL { url.appending(path: "Presets", directoryHint: .isDirectory) }
    var output: URL { url.appending(path: "Output", directoryHint: .isDirectory) }
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ipe-presets-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
    func write(_ json: String, named name: String = "icons.json") throws -> URL {
        let file = url.appending(path: name)
        try Data(json.utf8).write(to: file)
        return file
    }
}

/// The error message `PackLoader` gives for `json`, for comparing with the editor's live message.
private func loaderMessage(_ json: String) throws -> String {
    let fixture = try PackFixture()
    defer { try? FileManager.default.removeItem(at: fixture.folder) }
    let url = try fixture.write(json)
    do throws(PackError) {
        _ = try PackLoader.load(from: url)
        return "loaded"
    } catch {
        return error.message
    }
}

private func files(in folder: URL) -> Set<String> {
    Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
}

@MainActor
@Suite("image-playground-extender/08 Edit Packs and Presets", .timeLimit(.minutes(1)))
struct PresetLibraryTests {
    private let generator = RecordingGenerator()
    private let processing = RecordingProcessing()

    private func makeModel(_ sandbox: Sandbox) -> PresetLibraryModel {
        PresetLibraryModel(
            store: PresetStore(folder: sandbox.presets),
            generator: generator,
            outputRoot: sandbox.output,
            exporter: PackExporter(processing: processing)
        )
    }

    /// Edits the selected draft into a known valid Pack named `name` with Assets home and gear.
    private func setUpIcons(_ model: PresetLibraryModel, name: String = "icons") {
        model.edit { draft in
            draft.name = name
            draft.stylePrompt = "neon"
            draft.sizes = [64]
            draft.removeBackground = false
            draft.referenceImagePath = ""
            draft.assets = [AssetDraft(name: "home", prompt: "a house"), AssetDraft(name: "gear", prompt: "a gear")]
        }
    }

    private func runAndExport(_ model: PresetLibraryModel) async throws -> PackSession {
        let session = try #require(model.session)
        await session.run()
        session.autoPickFirst = true
        await session.export()
        return session
    }

    // MARK: AC1

    @Test("image-playground-extender/08#AC1 editing the Style prompt, reference image and background switch changes the next Generate and Export")
    func editsPackFieldsApplyToNextRun() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let reference = try sandbox.write("png", named: "anchor.png")
        let model = makeModel(sandbox)
        setUpIcons(model)
        let session = try #require(model.session)

        model.edit { $0.stylePrompt = "pastel watercolour" }
        model.edit { $0.referenceImagePath = reference.path }
        model.edit { $0.removeBackground = true }
        _ = try await runAndExport(model)

        #expect(model.session === session) // no reload: same session, new values
        #expect(generator.requests.map(\.prompts.first) == ["pastel watercolour", "pastel watercolour"])
        #expect(generator.requests.allSatisfy { $0.referenceImageURL?.path == reference.path })
        #expect(processing.removeBackgroundSeen == [true, true])
    }

    @Test("image-playground-extender/08#AC1 editing Pack sizes and the Asset list (add, remove, rename, prompt, per-Asset sizes) changes the next run and export")
    func editsAssetsApplyToNextRun() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)

        model.setSizesText("32, 16", forAsset: nil)
        let gear = try #require(model.draft?.assets.first { $0.name == "gear" })
        model.removeAsset(id: gear.id)
        model.addAsset()
        let added = try #require(model.draft?.assets.last)
        model.edit { draft in
            draft.assets[0].name = "house"
            draft.assets[0].prompt = "a cottage"
            draft.assets[1].name = "bolt"
            draft.assets[1].prompt = "a lightning bolt"
        }
        model.setSizesText("8", forAsset: added.id)
        _ = try await runAndExport(model)

        #expect(model.errorMessage == nil)
        #expect(generator.requests.map { $0.prompts.last } == ["a cottage", "a lightning bolt"])
        let folder = sandbox.output.appending(path: "icons")
        #expect(files(in: folder).subtracting(["_raw", PackExporter.markerFileName]) == ["house-32.png", "house-16.png", "bolt-8.png"])
    }

    @Test("image-playground-extender/08#AC1 an edit keeps Candidates and picks of Assets whose name and prompt are unchanged; a changed prompt clears that Asset")
    func editsKeepUnchangedCandidates() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)
        let session = try #require(model.session)
        await session.run()
        let home = session.pack.assets[0]
        session.pick(session.candidates(for: home)[1], for: home)

        model.edit { $0.stylePrompt = "other style" }
        model.edit { $0.assets[1].prompt = "a cog" }

        #expect(session.selectedCandidate(for: home) != nil)
        #expect(session.candidates(for: session.pack.assets[1]).isEmpty)
    }

    // MARK: AC2

    @Test("image-playground-extender/08#AC2 invalid edits show the same messages as loading a file")
    func invalidEditsMatchLoaderMessages() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        let base = #"{ "name": "icons", "stylePrompt": "neon", "sizes": [64], "assets": [ { "name": "home", "prompt": "a house" }, { "name": "gear", "prompt": "a gear" } ] }"#
        let cases: [(String, (PresetLibraryModel) -> Void)] = [
            (base.replacingOccurrences(of: #""neon""#, with: #""  ""#), { $0.edit { $0.stylePrompt = "  " } }),
            (base.replacingOccurrences(of: "[64]", with: #"[64, "abc"]"#), { $0.setSizesText("64, abc", forAsset: nil) }),
            (base.replacingOccurrences(of: "[64]", with: "[64, 12.5]"), { $0.setSizesText("64, 12.5", forAsset: nil) }),
            (base.replacingOccurrences(of: "[64]", with: "[]"), { $0.setSizesText("", forAsset: nil) }),
            (base.replacingOccurrences(of: "[64]", with: "[0]"), { $0.setSizesText("0", forAsset: nil) }),
            (base.replacingOccurrences(of: #""gear""#, with: #""Home""#), { $0.edit { $0.assets[1].name = "Home" } }),
            (base.replacingOccurrences(of: #""gear""#, with: #""a/b""#), { $0.edit { $0.assets[1].name = "a/b" } }),
            (base.replacingOccurrences(of: #""a gear""#, with: #""""#), { $0.edit { $0.assets[1].prompt = "" } }),
            (base.replacingOccurrences(of: #""a gear" }"#, with: #""a gear", "sizes": [-4] }"#),
             { m in m.setSizesText("-4", forAsset: m.draft!.assets[1].id) }),
            (base.replacingOccurrences(of: #""a gear" }"#, with: #""a gear", "sizes": [16, "x"] }"#),
             { m in m.setSizesText("16, x", forAsset: m.draft!.assets[1].id) }),
            (#"{ "name": "icons", "stylePrompt": "neon", "sizes": [64], "assets": [] }"#, { $0.edit { $0.assets = [] } }),
            (base.replacingOccurrences(of: #""name": "icons""#, with: #""name": ".hidden""#), { $0.edit { $0.name = ".hidden" } }),
            (base.replacingOccurrences(of: #""name": "icons""#, with: #""name": "icons", "referenceImage": "/nonexistent/anchor.png""#),
             { $0.edit { $0.referenceImagePath = "/nonexistent/anchor.png" } }),
        ]
        for (json, edit) in cases {
            setUpIcons(model)
            model.setSizesText("64", forAsset: nil)
            #expect(model.errorMessage == nil)
            edit(model)
            let expected = try loaderMessage(json)
            #expect(expected != "loaded")
            #expect(model.errorMessage == expected)
            #expect(model.canGenerate == false)
            #expect(model.canExport == false)
        }
    }

    @Test("image-playground-extender/08#AC2 Generate and Export are disabled while the Pack is invalid and enabled again once it is fixed")
    func invalidDisablesGenerateAndExport() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)
        #expect(model.canGenerate && model.canExport)

        model.edit { $0.stylePrompt = "" }
        #expect(!model.canGenerate && !model.canExport)
        #expect(model.errorMessage == "stylePrompt is missing or empty")

        model.edit { $0.stylePrompt = "neon" }
        #expect(model.canGenerate && model.canExport)
        #expect(model.errorMessage == nil)
    }

    @Test("image-playground-extender/08#AC2 the editor does not reformat sizes text while typing")
    func sizesTextKeptWhileTyping() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)

        model.setSizesText("64, ", forAsset: nil)

        #expect(model.sizesText(forAsset: nil) == "64, ")
        #expect(model.draft?.sizes == [64])
        #expect(model.errorMessage == nil)
    }

    // MARK: AC3

    @Test("image-playground-extender/08#AC3 the first launch creates one valid starter Preset")
    func firstLaunchStarter() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)

        #expect(model.presets.count == 1)
        #expect(model.selectedID == model.presets.first?.id)
        #expect(model.errorMessage == nil)
        #expect(model.canGenerate)
    }

    @Test("image-playground-extender/08#AC3 presets survive a relaunch, including an invalid draft and the edits made")
    func presetsSurviveRelaunch() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)
        model.newPreset()
        model.edit { $0.name = "half-done"; $0.stylePrompt = "" }

        let relaunched = makeModel(sandbox)

        #expect(relaunched.presets.map(\.name) == ["half-done", "icons"])
        let icons = try #require(relaunched.presets.first { $0.name == "icons" })
        relaunched.select(icons.id)
        #expect(relaunched.pack?.assets.map(\.name) == ["home", "gear"])
        relaunched.select(try #require(relaunched.presets.first { $0.name == "half-done" }).id)
        #expect(relaunched.errorMessage == "stylePrompt is missing or empty")
    }

    @Test("image-playground-extender/08#AC3 the owner can create, rename, duplicate, delete and switch Presets")
    func presetLifecycle() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)
        let icons = try #require(model.selectedID)

        model.newPreset()
        let created = try #require(model.selectedID)
        #expect(created != icons)
        #expect(model.presets.count == 2)
        #expect(model.errorMessage == nil)

        model.edit { $0.name = "renamed" }
        #expect(model.presets.contains { $0.id == created && $0.name == "renamed" })

        model.select(icons)
        model.duplicateSelected()
        let copy = try #require(model.selectedID)
        #expect(copy != icons)
        #expect(model.draft?.name == "icons copy")
        #expect(model.pack?.assets.map(\.name) == ["home", "gear"])
        #expect(model.session?.pack.id == copy)

        model.select(icons)
        #expect(model.draft?.name == "icons")
        #expect(model.session?.pack.id == icons)

        model.delete(id: created)
        #expect(Set(model.presets.map(\.id)) == [icons, copy])
        #expect(Set(makeModel(sandbox).presets.map(\.id)) == [icons, copy])
        #expect(!FileManager.default.fileExists(atPath: sandbox.presets.appending(path: "\(created.uuidString).json").path))

        model.delete(id: icons)
        #expect(model.selectedID == copy)
    }

    // MARK: AC4

    @Test("image-playground-extender/08#AC4 importing a valid Pack file creates and selects a new Preset with that Pack")
    func importValid() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        try FileManager.default.createDirectory(at: sandbox.url.appending(path: "refs"), withIntermediateDirectories: true)
        try Data("png".utf8).write(to: sandbox.url.appending(path: "refs/anchor.png"))
        let file = try sandbox.write("""
        { "stylePrompt": "neon", "referenceImage": "refs/anchor.png", "sizes": [64], "removeBackground": true,
          "assets": [ { "name": "home", "prompt": "a house", "sizes": [16] } ] }
        """, named: "imported.json")
        let model = makeModel(sandbox)
        let before = model.presets.count

        model.importPack(from: file)

        #expect(model.storeError == nil)
        #expect(model.presets.count == before + 1)
        #expect(model.draft?.name == "imported")
        var expected = try PackLoader.load(from: file)
        expected = Pack(
            name: expected.name, stylePrompt: expected.stylePrompt, referenceImageURL: expected.referenceImageURL,
            sizes: expected.sizes, removeBackground: expected.removeBackground, assets: expected.assets, id: try #require(model.selectedID)
        )
        #expect(model.pack == expected)
        // In the app the reference image is stored as an absolute path, so it no longer depends on the file's folder.
        #expect(model.draft?.referenceImagePath == sandbox.url.appending(path: "refs/anchor.png").standardizedFileURL.path)
    }

    @Test("image-playground-extender/08#AC4 importing an invalid Pack file shows the loader's error and adds no Preset")
    func importInvalid() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let json = #"{ "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#
        let file = try sandbox.write(json)
        let model = makeModel(sandbox)
        let before = model.presets

        model.importPack(from: file)

        #expect(model.storeError == "stylePrompt is missing or empty")
        #expect(model.presets == before)
        #expect(files(in: sandbox.presets).count == before.count)
    }

    @Test("image-playground-extender/08#AC4 exporting a Preset as Pack JSON round-trips to the same Pack, id included")
    func exportRoundTrip() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let reference = try sandbox.write("png", named: "anchor.png")
        let model = makeModel(sandbox)
        setUpIcons(model)
        model.edit {
            $0.referenceImagePath = reference.path
            $0.removeBackground = true
            $0.assets[1].sizes = [16, 32]
        }
        let target = sandbox.url.appending(path: "exported.json")

        model.exportPack(to: target)

        #expect(model.storeError == nil)
        #expect(try PackLoader.load(from: target) == model.pack)
    }

    @Test("image-playground-extender/08#AC4 importing a file whose id is already a Preset gives the new Preset a fresh id")
    func importDuplicateIdGetsFreshId() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)
        let original = try #require(model.selectedID)
        let target = sandbox.url.appending(path: "icons.json")
        model.exportPack(to: target)

        model.importPack(from: target)

        let imported = try #require(model.selectedID)
        #expect(imported != original)
        #expect(model.presets.count == 2)
        #expect(model.pack?.assets == (try PackLoader.load(from: target)).assets)
    }

    // MARK: AC5

    @Test("image-playground-extender/08#AC5 renaming a Preset keeps it the owner of its folders; another Preset cannot take them")
    func renameKeepsOwnership() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)
        let first = try await runAndExport(model)
        #expect(first.exportError == nil)

        model.edit { $0.name = "icons-v2" }
        let renamed = try await runAndExport(model)
        #expect(renamed.exportError == nil)
        #expect(files(in: sandbox.output) == ["icons", "icons-v2"])

        model.edit { $0.name = "icons" }
        let back = try await runAndExport(model)
        #expect(back.exportError == nil)

        let marker = try String(contentsOf: sandbox.output.appending(path: "icons-v2/\(PackExporter.markerFileName)"), encoding: .utf8)
        #expect(marker.trimmingCharacters(in: .whitespacesAndNewlines) == model.selectedID?.uuidString)
    }

    @Test("image-playground-extender/08#AC5 a second Preset with the same name is refused with a clear message and writes nothing")
    func sameNameRefused() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model)
        _ = try await runAndExport(model)
        let folder = sandbox.output.appending(path: "icons")
        let before = try Data(contentsOf: folder.appending(path: "home-64.png"))

        model.newPreset()
        setUpIcons(model)
        model.edit { $0.sizes = [32] }
        let second = try await runAndExport(model)
        await second.reexport()

        #expect(second.exportError?.contains("belongs to another Pack") == true)
        #expect(second.exportResult == nil)
        #expect(!files(in: folder).contains("home-32.png"))
        #expect(try Data(contentsOf: folder.appending(path: "home-64.png")) == before)
    }

    @Test("image-playground-extender/08#AC5 a folder marked with a Pack file path (before Preset ids) is treated as another owner")
    func legacyPathMarkerRefused() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let folder = sandbox.output.appending(path: "icons")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("/Users/me/packs/icons.json\n".utf8).write(to: folder.appending(path: PackExporter.markerFileName))
        let model = makeModel(sandbox)
        setUpIcons(model)

        let session = try await runAndExport(model)

        #expect(session.exportError?.contains("/Users/me/packs/icons.json") == true)
        #expect(session.exportError?.contains("exported before Presets") == true)
        #expect(files(in: folder) == [PackExporter.markerFileName])
    }

    @Test("image-playground-extender/08#AC5 a name another Preset already uses shows a warning while editing")
    func duplicateNameWarning() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model, name: "icons")
        model.newPreset()
        #expect(model.nameWarning == nil)

        model.edit { $0.name = "Icons" }
        #expect(model.nameWarning?.contains("Icons") == true)

        model.edit { $0.name = "icons-2" }
        #expect(model.nameWarning == nil)
    }

    @Test("image-playground-extender/08#AC5 importing a Pack whose name a Preset already uses gives it a unique name")
    func importGetsUniqueName() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        setUpIcons(model, name: "icons")
        let file = try sandbox.write(#"{ "name": "icons", "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#)

        model.importPack(from: file)

        #expect(model.draft?.name == "icons 2")
        #expect(model.nameWarning == nil)
    }

    @Test("image-playground-extender/08#AC3 a Preset file is identified by its file name, so stray or copied files cannot duplicate or strand a Preset")
    func presetIdentityFromFileName() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        try FileManager.default.createDirectory(at: sandbox.presets, withIntermediateDirectories: true)
        let id = UUID()
        let noIdJSON = #"{ "name": "handmade", "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#
        try Data(noIdJSON.utf8).write(to: sandbox.presets.appending(path: "\(id.uuidString).json"))
        // A Finder copy and a file with a non-UUID name: not Presets.
        try Data(noIdJSON.utf8).write(to: sandbox.presets.appending(path: "\(id.uuidString) copy.json"))
        try Data(noIdJSON.utf8).write(to: sandbox.presets.appending(path: "notes.json"))
        let store = PresetStore(folder: sandbox.presets)

        #expect(store.list().map(\.id) == [id])
        #expect(store.list().map(\.id) == [id]) // stable across reads

        let model = makeModel(sandbox)
        model.edit { $0.stylePrompt = "edited" }
        #expect(PresetStore(folder: sandbox.presets).list().map(\.id) == [id]) // no second file appeared
        model.delete(id: id)
        #expect(model.storeError == nil)
        #expect(!files(in: sandbox.presets).contains("\(id.uuidString).json"))
    }

    // MARK: Earlier criteria, now through import (the window no longer opens Pack files directly)

    @Test("image-playground-extender/03#AC6 after importing a valid Pack the model exposes its Assets and no error")
    func importedPackShowsAssets() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let file = try sandbox.write("""
        { "stylePrompt": "neon", "sizes": [64], "assets": [
          { "name": "home", "prompt": "a house" }, { "name": "gear", "prompt": "a gear", "sizes": [32, 16] } ] }
        """)
        let model = makeModel(sandbox)

        model.importPack(from: file)

        #expect(model.errorMessage == nil && model.storeError == nil)
        #expect(model.pack?.assets.map(\.name) == ["home", "gear"])
        #expect(model.pack?.stylePrompt == "neon")
    }

    @Test("image-playground-extender/04#AC6 the selected Preset has a run session for its Pack; it follows the selection")
    func sessionFollowsSelection() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        let first = try #require(model.selectedID)
        #expect(model.session?.pack == model.pack)
        #expect(model.session?.isRunning == false)

        model.newPreset()

        #expect(model.session?.pack.id == model.selectedID)
        #expect(model.session?.pack.id != first)
    }

    @Test("image-playground-extender/08#AC3 the app hosting the tests does not use the owner's Presets folder")
    func testHostUsesTempPresets() {
        #expect(ContentView.presetsFolder != PresetStore.defaultFolder)
        #expect(PresetStore.defaultFolder.path.hasSuffix("Library/Application Support/ImagePlaygroundExtender/Presets"))
    }

    // MARK: Smoke

    // Smoke test only: proves the views construct with and without a selection. Layout is a manual check.
    @Test("image-playground-extender/08#AC1 smoke: the Preset library and editor views construct")
    func viewsBuild() throws {
        let sandbox = try Sandbox()
        defer { sandbox.remove() }
        let model = makeModel(sandbox)
        _ = PresetLibraryView(model: model).body
        _ = PackEditorView(model: model).body
        model.edit { $0.stylePrompt = "" }
        _ = PackEditorView(model: model).body
        model.delete(id: try #require(model.selectedID))
        _ = PresetLibraryView(model: model).body
    }
}
