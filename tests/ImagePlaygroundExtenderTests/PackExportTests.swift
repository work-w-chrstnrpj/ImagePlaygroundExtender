import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

/// Counts `generate` calls and returns `request.count` solid images of `width` x `height`;
/// Candidate `i` has red channel `colors[i]`, so a test can tell from a file which Candidate was exported.
private final class CountingGenerator: ImageGenerating {
    static let colors: [UInt8] = [40, 100, 160, 220]

    private let calls = Mutex(0)
    private let width: Int
    private let height: Int

    init(width: Int = 1024, height: Int = 1024) {
        self.width = width
        self.height = height
    }

    var generateCalls: Int { calls.withLock { $0 } }

    func checkAvailability() async throws(ImageGenerationError) {}

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        calls.withLock { $0 += 1 }
        return (0..<request.count).map { solid(red: Self.colors[$0 % Self.colors.count], width: width, height: height) }
    }
}

private func solid(red: UInt8, width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: CGFloat(red) / 255, green: 0.2, blue: 0.8, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

/// A temp output root; each test removes it with `defer { root.remove() }`.
private struct TempRoot {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ipe-export-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
}

private func makePack(
    name: String = "icons",
    sizes: [Int] = [64, 128],
    assets: [(String, [Int]?)] = [("home", nil), ("gear", nil)],
    owner: UUID = packA
) -> Pack {
    Pack(
        name: name, stylePrompt: "neon", referenceImageURL: nil, sizes: sizes, removeBackground: false,
        assets: assets.map { Asset(name: $0.0, prompt: "a \($0.0)", sizeOverride: $0.1) },
        id: owner
    )
}

/// Two fixed Pack ids, so separate sessions of "the same Pack" share a folder and a different Pack does not.
private let packA = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
private let packB = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!

/// Width and height read back from the PNG file.
private func pixelSize(of url: URL) -> (Int, Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    return (image.width, image.height)
}

/// Red channel of the centre pixel of the PNG file.
private func centreRed(of url: URL) -> UInt8? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(image, in: CGRect(x: -image.width / 2, y: -image.height / 2, width: image.width, height: image.height))
    return pixel[0]
}

private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

/// Fills every image with one colour; fails for the Assets named in `failing`.
private struct PaintProcessing: RawProcessing {
    var failing: Set<String> = []
    func process(_ raw: CGImage, asset: Asset, pack: Pack) async throws -> ProcessedRaw {
        struct Boom: Error, LocalizedError { var errorDescription: String? { "processing failed" } }
        if failing.contains(asset.name) { throw Boom() }
        return ProcessedRaw(image: solid(red: 7, width: raw.width, height: raw.height), warning: "painted")
    }
}

@MainActor
@Suite("image-playground-extender/05 Pick and export")
struct PackExportTests {

    private func ranSession(_ pack: Pack, _ generator: CountingGenerator, root: URL) async -> PackSession {
        let session = PackSession(pack: pack, generator: generator, outputRoot: root)
        await session.run()
        return session
    }

    @Test("image-playground-extender/05#AC1 exporting picked Candidates writes _raw/<asset>.png and <asset>-<size>.png per target size")
    func exportWritesRawAndSizes() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack()
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        let home = pack.assets[0], gear = pack.assets[1]
        session.pick(session.candidates(for: home)[2], for: home)
        session.pick(session.candidates(for: gear)[1], for: gear)
        #expect(session.selectedCandidate(for: home) == session.candidates(for: home)[2])

        await session.export()

        let folder = root.url.appending(path: "icons")
        #expect(session.exportError == nil)
        #expect(session.exportResult?.folder.standardizedFileURL == folder.standardizedFileURL)
        for name in ["_raw/home.png", "_raw/gear.png", "home-64.png", "home-128.png", "gear-64.png", "gear-128.png"] {
            #expect(exists(folder.appending(path: name)), "\(name) missing")
        }
        #expect(session.exportResult?.written.count == 6)
        // The picked Candidate, not another one, is what was exported.
        #expect(centreRed(of: folder.appending(path: "_raw/home.png")) == CountingGenerator.colors[2])
        #expect(centreRed(of: folder.appending(path: "_raw/gear.png")) == CountingGenerator.colors[1])
        #expect(centreRed(of: folder.appending(path: "home-64.png")).map { abs(Int($0) - 160) <= 2 } == true)
    }

    @Test("image-playground-extender/05#AC1 picking a Candidate that is not one of the Asset's Candidates is ignored")
    func pickForeignCandidateIgnored() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack()
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        session.pick(session.candidates(for: pack.assets[1])[0], for: pack.assets[0])
        #expect(session.selectedCandidate(for: pack.assets[0]) == nil)
    }

    @Test("image-playground-extender/05#AC2 exported PNGs have exactly the requested dimensions, read from the files")
    func exactDimensions() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [16, 100, 512, 1024], assets: [("home", nil)])
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        session.autoPickFirst = true

        await session.export()

        let folder = root.url.appending(path: "icons")
        for size in [16, 100, 512, 1024] {
            let size2 = pixelSize(of: folder.appending(path: "home-\(size).png"))
            #expect(size2?.0 == size && size2?.1 == size, "home-\(size).png is \(String(describing: size2))")
        }
        #expect(pixelSize(of: folder.appending(path: "_raw/home.png")).map { $0 == (1024, 1024) } == true)
    }

    @Test("image-playground-extender/05#AC2 a non-square Raw image is centre-cropped to exact squares")
    func nonSquareRawIsSquare() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [256], assets: [("wide", nil)])
        let session = await ranSession(pack, CountingGenerator(width: 1024, height: 768), root: root.url)
        session.autoPickFirst = true

        await session.export()

        let size = pixelSize(of: root.url.appending(path: "icons/wide-256.png"))
        #expect(size?.0 == 256 && size?.1 == 256)
        #expect(pixelSize(of: root.url.appending(path: "icons/_raw/wide.png")).map { $0 == (1024, 768) } == true)
    }

    @Test("image-playground-extender/05#AC3 a target size larger than the Raw image is flagged and not written")
    func oversizeFlagged() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [64, 800, 2048], assets: [("wide", nil)])
        let session = await ranSession(pack, CountingGenerator(width: 1024, height: 768), root: root.url)
        session.autoPickFirst = true

        await session.export()

        let folder = root.url.appending(path: "icons")
        #expect(exists(folder.appending(path: "wide-64.png")))
        #expect(!exists(folder.appending(path: "wide-800.png"))) // 800 > 768, the shorter side
        #expect(!exists(folder.appending(path: "wide-2048.png")))
        #expect(session.exportResult?.oversize == [
            OversizeFlag(asset: "wide", size: 800, rawWidth: 1024, rawHeight: 768),
            OversizeFlag(asset: "wide", size: 2048, rawWidth: 1024, rawHeight: 768),
        ])
    }

    @Test("image-playground-extender/05#AC4 per-Asset size overrides replace the Pack sizes for that Asset only")
    func overridesPerAsset() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [64, 128], assets: [("home", nil), ("favicon", [16, 32])])
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        session.autoPickFirst = true

        await session.export()

        let folder = root.url.appending(path: "icons")
        let pngs = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".png") }.sorted()
        #expect(pngs == ["favicon-16.png", "favicon-32.png", "home-128.png", "home-64.png"])
    }

    @Test("image-playground-extender/05#AC5 auto-pick-first exports the first Candidate of every Asset with no selection")
    func autoPickFirst() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [32])
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        session.autoPickFirst = true

        await session.export()

        let folder = root.url.appending(path: "icons")
        #expect(centreRed(of: folder.appending(path: "_raw/home.png")) == CountingGenerator.colors[0])
        #expect(centreRed(of: folder.appending(path: "_raw/gear.png")) == CountingGenerator.colors[0])
        #expect(session.exportResult?.skipped == [])
    }

    @Test("image-playground-extender/05#AC5 an explicit pick wins over auto-pick-first; without either an Asset is skipped")
    func pickBeatsAutoAndUnpickedSkipped() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [32])
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        session.pick(session.candidates(for: pack.assets[0])[3], for: pack.assets[0])

        await session.export()
        #expect(session.exportResult?.skipped == ["gear"])
        #expect(!exists(root.url.appending(path: "icons/_raw/gear.png")))

        session.autoPickFirst = true
        await session.export()
        #expect(centreRed(of: root.url.appending(path: "icons/_raw/home.png")) == CountingGenerator.colors[3])
        #expect(centreRed(of: root.url.appending(path: "icons/_raw/gear.png")) == CountingGenerator.colors[0])
    }

    @Test("image-playground-extender/05#AC5 with nothing picked and auto-pick off, export writes nothing and says why")
    func nothingToExport() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let session = await ranSession(makePack(), CountingGenerator(), root: root.url)

        await session.export()

        #expect(session.exportError != nil)
        #expect(!exists(root.url.appending(path: "icons")))
    }

    @Test("image-playground-extender/05#AC6 re-exporting with changed sizes reads _raw/ and calls the generator zero times")
    func reexportFromRaw() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let firstGenerator = CountingGenerator()
        let first = await ranSession(makePack(sizes: [64]), firstGenerator, root: root.url)
        first.autoPickFirst = true
        await first.export()
        let callsAfterFirstRun = firstGenerator.generateCalls

        // The owner edits the sizes and reopens the Pack: a new session that never generates.
        let generator = CountingGenerator()
        let edited = makePack(sizes: [32, 256], assets: [("home", nil), ("gear", [16])])
        let second = PackSession(pack: edited, generator: generator, outputRoot: root.url)

        await second.reexport()

        let folder = root.url.appending(path: "icons")
        #expect(generator.generateCalls == 0)
        #expect(firstGenerator.generateCalls == callsAfterFirstRun)
        #expect(second.exportError == nil)
        #expect(second.exportResult?.failures == [])
        #expect(pixelSize(of: folder.appending(path: "home-256.png")).map { $0 == (256, 256) } == true)
        #expect(pixelSize(of: folder.appending(path: "home-32.png")).map { $0 == (32, 32) } == true)
        #expect(pixelSize(of: folder.appending(path: "gear-16.png")).map { $0 == (16, 16) } == true)
        #expect(second.exportResult?.written.count == 3) // _raw/ is read, not rewritten
    }

    @Test("image-playground-extender/05#AC6 re-export reports an Asset with no Raw image and still exports the others")
    func reexportMissingRaw() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let first = await ranSession(makePack(sizes: [64], assets: [("home", nil)]), CountingGenerator(), root: root.url)
        first.autoPickFirst = true
        await first.export()

        let second = PackSession(pack: makePack(sizes: [32]), generator: CountingGenerator(), outputRoot: root.url)
        await second.reexport()

        #expect(exists(root.url.appending(path: "icons/home-32.png")))
        #expect(second.exportResult?.failures.map(\.asset) == ["gear"])
    }

    @Test("image-playground-extender/05#AC7 exporting refuses a folder that belongs to a different Pack (by id since 08#AC5)")
    func refusesOtherPacksFolder() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let mine = await ranSession(makePack(sizes: [64], owner: packA), CountingGenerator(), root: root.url)
        mine.autoPickFirst = true
        await mine.export()
        let homeBefore = try Data(contentsOf: root.url.appending(path: "icons/home-64.png"))

        let other = await ranSession(makePack(sizes: [64], owner: packB), CountingGenerator(width: 512, height: 512), root: root.url)
        other.autoPickFirst = true
        await other.export()
        await other.reexport()

        #expect(other.exportError?.contains(packA.uuidString) == true)
        #expect(other.exportResult == nil)
        #expect(try Data(contentsOf: root.url.appending(path: "icons/home-64.png")) == homeBefore)
        #expect(pixelSize(of: root.url.appending(path: "icons/_raw/home.png")).map { $0 == (1024, 1024) } == true)
    }

    @Test("image-playground-extender/05#AC7 exporting refuses an existing non-empty folder the app did not create")
    func refusesForeignFolder() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let folder = root.url.appending(path: "icons")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: folder.appending(path: "notes.txt"))
        let session = await ranSession(makePack(), CountingGenerator(), root: root.url)
        session.autoPickFirst = true

        await session.export()

        #expect(session.exportError != nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["notes.txt"])
    }

    @Test("image-playground-extender/05#AC7 the same Pack exports again into its own folder")
    func samePackReexportsIntoOwnFolder() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let session = await ranSession(makePack(sizes: [64]), CountingGenerator(), root: root.url)
        session.autoPickFirst = true
        await session.export()
        await session.export()
        #expect(session.exportError == nil)
        #expect(session.exportResult?.written.count == 4)
    }

    @Test("image-playground-extender/05#AC1 exporting a different pick keeps the earlier Raw image in _raw/.previous")
    func exportKeepsEarlierRaw() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [64], assets: [("home", nil)])
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        let home = pack.assets[0]
        session.pick(session.candidates(for: home)[0], for: home)
        await session.export()
        await session.export() // Same Raw again: nothing to keep.
        let previous = root.url.appending(path: "icons/_raw/.previous")
        #expect(!exists(previous))

        session.pick(session.candidates(for: home)[2], for: home)
        await session.export()

        #expect(centreRed(of: root.url.appending(path: "icons/_raw/home.png")) == CountingGenerator.colors[2])
        let kept = try FileManager.default.contentsOfDirectory(at: previous, includingPropertiesForKeys: nil)
        #expect(kept.count == 1)
        #expect(kept.first.map { $0.lastPathComponent.hasPrefix("home-") } == true)
        #expect(kept.first.flatMap(centreRed) == CountingGenerator.colors[0])
    }

    @Test("image-playground-extender/05#AC3 a target size equal to the Raw image's shorter side is written")
    func sizeEqualToShorterSide() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [768], assets: [("wide", nil)])
        let session = await ranSession(pack, CountingGenerator(width: 1024, height: 768), root: root.url)
        session.autoPickFirst = true

        await session.export()

        #expect(pixelSize(of: root.url.appending(path: "icons/wide-768.png")).map { $0 == (768, 768) } == true)
        #expect(session.exportResult?.oversize == [])
    }

    @Test("image-playground-extender/05#AC6 re-export with no earlier export writes nothing and says so")
    func reexportWithoutExport() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let session = PackSession(pack: makePack(), generator: CountingGenerator(), outputRoot: root.url)

        await session.reexport()

        #expect(session.exportError?.contains("export") == true)
        #expect(!exists(root.url.appending(path: "icons")))
    }

    @Test("image-playground-extender/05#AC7 a Pack whose name differs only in case does not take another Pack's folder")
    func refusesCaseOnlyDifferentName() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let mine = await ranSession(makePack(name: "icons", sizes: [64], owner: packA), CountingGenerator(), root: root.url)
        mine.autoPickFirst = true
        await mine.export()
        let homeBefore = try Data(contentsOf: root.url.appending(path: "icons/home-64.png"))

        let other = await ranSession(makePack(name: "Icons", sizes: [64], owner: packB), CountingGenerator(width: 512, height: 512), root: root.url)
        other.autoPickFirst = true
        await other.export()

        #expect(other.exportError != nil)
        #expect(try Data(contentsOf: root.url.appending(path: "icons/home-64.png")) == homeBefore)
    }

    @Test("image-playground-extender/05#AC7 a later session of the same Pack id keeps its folder, whatever the marker's letter case")
    func samePackIdKeepsFolder() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let first = await ranSession(makePack(sizes: [64]), CountingGenerator(), root: root.url)
        first.autoPickFirst = true
        await first.export()
        let marker = root.url.appending(path: "icons/\(PackExporter.markerFileName)")
        try Data((packA.uuidString.lowercased() + "\n").utf8).write(to: marker)

        let later = await ranSession(makePack(sizes: [64]), CountingGenerator(), root: root.url)
        later.autoPickFirst = true
        await later.export()

        #expect(later.exportError == nil)
    }

    @Test("image-playground-extender/05 the Raw processing step runs before resizing, never on _raw/, and one failing Asset does not stop the others")
    func processingHook() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [32])
        let generator = CountingGenerator()
        let session = PackSession(
            pack: pack, generator: generator, outputRoot: root.url,
            exporter: PackExporter(processing: PaintProcessing(failing: ["home"]))
        )
        await session.run()
        session.autoPickFirst = true

        await session.export()

        let folder = root.url.appending(path: "icons")
        #expect(centreRed(of: folder.appending(path: "_raw/gear.png")) == CountingGenerator.colors[0])
        #expect(centreRed(of: folder.appending(path: "gear-32.png")).map { abs(Int($0) - 7) <= 2 } == true)
        #expect(!exists(folder.appending(path: "home-32.png")))
        #expect(exists(folder.appending(path: "_raw/home.png"))) // Raw is kept even when processing fails
        #expect(session.exportResult?.failures == [AssetMessage(asset: "home", message: "processing failed")])
        #expect(session.exportResult?.warnings == [AssetMessage(asset: "gear", message: "painted")])
    }

    @Test("image-playground-extender/05 a new run clears earlier picks")
    func runClearsPicks() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack()
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        session.pick(session.candidates(for: pack.assets[0])[1], for: pack.assets[0])
        await session.run(all: true)   // every Asset is checked after a run (ticket 17), so a new run is Regenerate all
        #expect(session.selectedCandidate(for: pack.assets[0]) == nil)
    }

    @Test("image-playground-extender/05 the default output root is ~/Pictures/ImagePlaygroundExtender")
    func defaultRoot() {
        #expect(PackExporter.defaultOutputRoot.path.hasSuffix("/Pictures/ImagePlaygroundExtender"))
    }

    // Smoke test only: proves the run view constructs with picks, auto-pick and an export result. The look is a manual check.
    @Test("image-playground-extender/05#AC1 smoke: the run view constructs with a pick and an export result")
    func runViewBuilds() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(sizes: [64, 4096])
        let session = await ranSession(pack, CountingGenerator(), root: root.url)
        session.pick(session.candidates(for: pack.assets[0])[1], for: pack.assets[0])
        _ = RunView(session: session).body
        await session.export()
        _ = RunView(session: session).body
    }
}
