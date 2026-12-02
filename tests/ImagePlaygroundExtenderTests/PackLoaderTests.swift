import Foundation
import Testing
@testable import ImagePlaygroundExtender

/// Writes Pack JSON (and optional extra files) into a fresh temporary folder for one test.
struct PackFixture {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PackLoaderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func write(_ json: String, named fileName: String = "icons.json") throws -> URL {
        let url = folder.appendingPathComponent(fileName)
        try Data(json.utf8).write(to: url)
        return url
    }

    func touch(_ relativePath: String) throws {
        let url = folder.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: url)
    }
}

private struct PackUnexpectedlyLoaded: Error {}

/// Loads `json` and returns the PackError, failing the test if the Pack loads.
private func loadError(_ json: String, in fixture: PackFixture? = nil) throws -> PackError {
    let fixture = try fixture ?? PackFixture()
    let url = try fixture.write(json)
    do {
        let pack = try PackLoader.load(from: url)
        Issue.record("Expected a PackError, but the Pack loaded: \(pack)")
        throw PackUnexpectedlyLoaded()
    } catch let error as PackError {
        return error
    }
}

/// A minimal valid Pack body with one field replaced, for single-fault tests.
private func pack(stylePrompt: String = #""s""#, sizes: String = "[64]", assets: String = #"[ { "name": "a", "prompt": "b" } ]"#) -> String {
    #"{ "stylePrompt": \#(stylePrompt), "sizes": \#(sizes), "assets": \#(assets) }"#
}

@Suite("image-playground-extender/03 Pack loading")
struct PackLoaderTests {

    // MARK: AC1

    @Test("image-playground-extender/03#AC1 a valid Pack file loads with style prompt, sizes, background flag and Assets")
    func validPackLoads() throws {
        let fixture = try PackFixture()
        try fixture.touch("refs/anchor.png")
        let url = try fixture.write("""
        {
          "name": "cyberpunk-icons",
          "stylePrompt": "  neon cyberpunk icon, dark background  ",
          "referenceImage": "refs/anchor.png",
          "sizes": [64, 128],
          "removeBackground": true,
          "assets": [
            { "name": "home", "prompt": "a house" },
            { "name": "settings", "prompt": "a gear", "sizes": [32] }
          ]
        }
        """)

        let pack = try PackLoader.load(from: url)

        #expect(pack.name == "cyberpunk-icons")
        #expect(pack.stylePrompt == "neon cyberpunk icon, dark background")
        #expect(pack.sizes == [64, 128])
        #expect(pack.removeBackground == true)
        #expect(pack.referenceImageURL == fixture.folder.appendingPathComponent("refs/anchor.png").standardizedFileURL)
        #expect(pack.assets.map(\.name) == ["home", "settings"])
        #expect(pack.assets.map(\.prompt) == ["a house", "a gear"])
        #expect(pack.assets[0].sizeOverride == nil)
        #expect(pack.targetSizes(for: pack.assets[0]) == [64, 128])
        #expect(pack.targetSizes(for: pack.assets[1]) == [32])
    }

    @Test("image-playground-extender/03#AC1 optional fields take defaults: name from the file, no reference image, background removal off")
    func optionalFieldsDefault() throws {
        let url = try PackFixture().write(pack(), named: "my-pack.json")

        let loaded = try PackLoader.load(from: url)

        #expect(loaded.name == "my-pack")
        #expect(loaded.referenceImageURL == nil)
        #expect(loaded.removeBackground == false)
    }

    @Test("image-playground-extender/08#AC4 a Pack file's id is kept; a file without one gets a new id each time it is read")
    func packId() throws {
        let fixture = try PackFixture()
        let id = UUID()
        let withId = try fixture.write(#"{ "id": "\#(id.uuidString)", "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#, named: "with.json")
        let withoutId = try fixture.write(pack(), named: "without.json")

        #expect(try PackLoader.load(from: withId).id == id)
        #expect(try PackLoader.load(from: withoutId).id != PackLoader.load(from: withoutId).id)
    }

    @Test("image-playground-extender/08#AC4 an id that is not a UUID is rejected naming the field")
    func badIdRejected() throws {
        let error = try loadError(#"{ "id": "nope", "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#)
        #expect(error.message == "id must be a UUID string")
    }

    @Test("image-playground-extender/03#AC1 the committed example Pack loads")
    func examplePackLoads() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let loaded = try PackLoader.load(from: repoRoot.appendingPathComponent("examples/cyberpunk-icons.json"))
        #expect(loaded.assets.count >= 6)
    }

    @Test("image-playground-extender/03#AC1 a file that is not JSON is rejected with a readable error")
    func notJSONRejected() throws {
        let error = try loadError("this is not json")
        #expect(error == .notJSON)
        #expect(error.message.contains("not valid JSON"))
    }

    @Test("image-playground-extender/03#AC1 a missing file is rejected with a readable error")
    func missingFileRejected() throws {
        let url = try PackFixture().folder.appendingPathComponent("absent.json")
        #expect(throws: PackError.unreadable(path: url.path)) { try PackLoader.load(from: url) }
    }

    // MARK: AC2

    @Test("image-playground-extender/03#AC2 a missing style prompt is rejected naming the field")
    func missingStylePrompt() throws {
        let error = try loadError(#"{ "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#)
        #expect(error == .missingOrEmpty(field: "stylePrompt"))
        #expect(error.message == "stylePrompt is missing or empty")
    }

    @Test("image-playground-extender/03#AC2 an empty or blank style prompt is rejected naming the field", arguments: [#""""#, #""   \n ""#])
    func emptyStylePrompt(value: String) throws {
        let error = try loadError(pack(stylePrompt: value))
        #expect(error == .missingOrEmpty(field: "stylePrompt"))
    }

    @Test("image-playground-extender/03#AC2 a style prompt that is not text is rejected naming the field")
    func nonTextStylePrompt() throws {
        let error = try loadError(pack(stylePrompt: "42"))
        #expect(error == .wrongType(field: "stylePrompt", expected: "text"))
        #expect(error.message == "stylePrompt must be text")
    }

    // MARK: AC3

    @Test("image-playground-extender/03#AC3 an empty Asset list is rejected", arguments: [#""assets": [], "#, ""])
    func emptyAssets(assetsField: String) throws {
        let error = try loadError(#"{ \#(assetsField)"stylePrompt": "s", "sizes": [64] }"#)
        #expect(error == .noAssets)
        #expect(error.message.contains("assets"))
    }

    @Test("image-playground-extender/03#AC3 duplicate Asset names are rejected naming the duplicate, ignoring case")
    func duplicateAssetNames() throws {
        let error = try loadError(pack(assets: """
        [ { "name": "home", "prompt": "a" }, { "name": "gear", "prompt": "b" }, { "name": "Home", "prompt": "c" } ]
        """))
        #expect(error == .duplicateAssetName("Home"))
        #expect(error.message == "Asset name 'Home' is used more than once")
    }

    @Test("image-playground-extender/03#AC3 names that differ only in Unicode composition are duplicates")
    func duplicateAssetNamesUnicode() throws {
        let composed = "caf\u{00E9}", decomposed = "cafe\u{0301}"
        let error = try loadError(pack(assets: """
        [ { "name": "\(composed)", "prompt": "a" }, { "name": "\(decomposed)", "prompt": "b" } ]
        """))
        #expect(error == .duplicateAssetName(decomposed))
    }

    @Test("image-playground-extender/03#AC3 an Asset with a missing name or prompt is rejected naming the field")
    func assetMissingFields() throws {
        let noName = try loadError(pack(assets: #"[ { "prompt": "b" } ]"#))
        #expect(noName == .missingOrEmpty(field: "assets[0].name"))
        let blankPrompt = try loadError(pack(assets: #"[ { "name": "a", "prompt": "b" }, { "name": "c", "prompt": " " } ]"#))
        #expect(blankPrompt == .missingOrEmpty(field: "assets[1].prompt"))
    }

    @Test("image-playground-extender/03#AC3 an Asset name that is not a safe file name is rejected", arguments: ["a/b", "a:b", ".hidden"])
    func unsafeAssetName(name: String) throws {
        let error = try loadError(pack(assets: #"[ { "name": "\#(name)", "prompt": "b" } ]"#))
        #expect(error == .unsafeName(field: "assets[0].name", value: name))
        #expect(error.message.contains("assets[0].name"))
    }

    // MARK: AC4

    @Test("image-playground-extender/03#AC4 a non-positive Pack size is rejected", arguments: [0, -32])
    func nonPositivePackSize(size: Int) throws {
        let error = try loadError(pack(sizes: "[64, \(size)]"))
        #expect(error == .nonPositiveSize(field: "sizes", value: size))
        #expect(error.message == "sizes contains \(size); sizes must be positive integers")
    }

    @Test("image-playground-extender/03#AC4 a non-numeric Pack size is rejected with a readable message", arguments: [#""64""#, "12.5", "1e20", "true", "null", "{}"])
    func nonNumericPackSize(size: String) throws {
        let error = try loadError(pack(sizes: "[\(size)]"))
        #expect(error == .wrongType(field: "sizes[0]", expected: "a positive integer"))
        #expect(error.message == "sizes[0] must be a positive integer")
    }

    @Test("image-playground-extender/03#AC4 missing, empty or non-list Pack sizes are rejected")
    func missingPackSizes() throws {
        let missing = try loadError(#"{ "stylePrompt": "s", "assets": [ { "name": "a", "prompt": "b" } ] }"#)
        #expect(missing == .missingOrEmpty(field: "sizes"))
        #expect(try loadError(pack(sizes: "[]")) == .missingOrEmpty(field: "sizes"))
        #expect(try loadError(pack(sizes: "64")) == .wrongType(field: "sizes", expected: "a list of positive integers"))
    }

    @Test("image-playground-extender/03#AC4 a non-positive per-Asset size override is rejected")
    func nonPositiveAssetSize() throws {
        let error = try loadError(pack(assets: """
        [ { "name": "a", "prompt": "b" }, { "name": "c", "prompt": "d", "sizes": [16, 0] } ]
        """))
        #expect(error == .nonPositiveSize(field: "assets[1].sizes", value: 0))
        #expect(error.message == "assets[1].sizes contains 0; sizes must be positive integers")
    }

    @Test("image-playground-extender/03#AC4 a non-numeric per-Asset size override is rejected with a readable message")
    func nonNumericAssetSize() throws {
        let error = try loadError(pack(assets: #"[ { "name": "a", "prompt": "b", "sizes": [32, "big"] } ]"#))
        #expect(error == .wrongType(field: "assets[0].sizes[1]", expected: "a positive integer"))
    }

    @Test("image-playground-extender/03#AC4 an empty per-Asset size override is rejected")
    func emptyAssetSizes() throws {
        let error = try loadError(pack(assets: #"[ { "name": "a", "prompt": "b", "sizes": [] } ]"#))
        #expect(error == .missingOrEmpty(field: "assets[0].sizes"))
    }

    // MARK: AC5

    @Test("image-playground-extender/03#AC5 a reference image path that does not exist is rejected")
    func missingReferenceImage() throws {
        let fixture = try PackFixture()
        let error = try loadError(#"{ "referenceImage": "refs/nope.png", "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#, in: fixture)
        let expectedPath = fixture.folder.appendingPathComponent("refs/nope.png").standardizedFileURL.path
        #expect(error == .referenceImageNotFound(path: expectedPath))
        #expect(error.message == "referenceImage not found: \(expectedPath)")
    }

    @Test("image-playground-extender/03#AC5 a reference image path that is a folder is rejected")
    func referenceImageIsFolder() throws {
        let fixture = try PackFixture()
        try fixture.touch("refs/anchor.png")
        let error = try loadError(#"{ "referenceImage": "refs", "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#, in: fixture)
        #expect(error == .referenceImageNotFound(path: fixture.folder.appendingPathComponent("refs").standardizedFileURL.path))
    }

    @Test("image-playground-extender/03#AC5 an absolute reference image path that exists loads")
    func absoluteReferenceImage() throws {
        let fixture = try PackFixture()
        try fixture.touch("anchor.png")
        let absolute = fixture.folder.appendingPathComponent("anchor.png").standardizedFileURL.path
        let url = try fixture.write(#"{ "referenceImage": "\#(absolute)", "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#)
        let loaded = try PackLoader.load(from: url)
        #expect(loaded.referenceImageURL?.path == absolute)
    }
}
