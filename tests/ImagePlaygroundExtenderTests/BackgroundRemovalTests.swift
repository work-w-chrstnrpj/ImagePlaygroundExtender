import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

/// A red disc on a light grey background, which the on-device Vision model finds as a foreground.
/// `withAlphaChannel` gives the image an alpha channel that is fully opaque, like a model image may have.
private func subject(size: Int = 1024, withAlphaChannel: Bool = false) -> CGImage {
    let context = opaqueContext(size: size, alphaChannel: withAlphaChannel)
    context.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
    let disc = CGFloat(size) * 0.5
    context.fillEllipse(in: CGRect(x: (CGFloat(size) - disc) / 2, y: (CGFloat(size) - disc) / 2, width: disc, height: disc))
    return context.makeImage()!
}

/// One flat colour: Vision finds no foreground in it.
private func blank(size: Int = 1024) -> CGImage {
    let context = opaqueContext(size: size, alphaChannel: false)
    context.setFillColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    return context.makeImage()!
}

private func opaqueContext(size: Int, alphaChannel: Bool) -> CGContext {
    CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: (alphaChannel ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
    )!
}

/// Counts `generate` calls. Assets whose prompt mentions "blank" get a flat image, the others the disc subject.
private final class SubjectGenerator: ImageGenerating {
    private let calls = Mutex(0)
    private let withAlphaChannel: Bool

    init(withAlphaChannel: Bool = false) {
        self.withAlphaChannel = withAlphaChannel
    }

    var generateCalls: Int { calls.withLock { $0 } }

    func checkAvailability() async throws(ImageGenerationError) {}

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        calls.withLock { $0 += 1 }
        let isBlank = request.prompts.contains { $0.contains("blank") }
        return (0..<request.count).map { _ in isBlank ? blank() : subject(withAlphaChannel: withAlphaChannel) }
    }
}

/// A temp output root; each test removes it with `defer { root.remove() }`.
private struct TempRoot {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ipe-bg-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
}

private func makePack(removeBackground: Bool, sizes: [Int] = [128], assets: [String] = ["home"]) -> Pack {
    Pack(
        name: "icons", stylePrompt: "neon", referenceImageURL: nil, sizes: sizes, removeBackground: removeBackground,
        assets: assets.map { Asset(name: $0, prompt: "a \($0)", sizeOverride: nil) },
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000006")!
    )
}

private func image(at url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

private func hasAlphaChannel(_ image: CGImage) -> Bool {
    ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
}

/// Alpha of the pixel at (`x`, `y`), measured from the top-left corner.
private func alpha(of image: CGImage, x: Int, y: Int) -> UInt8 {
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    return pixel[3]
}

/// Corners transparent and centre opaque: the background was removed around a centred subject.
/// Allows a little softness, since the real Vision mask may change slightly between OS versions.
private func expectCutOut(_ url: URL, sourceLocation: SourceLocation = #_sourceLocation) {
    guard let image = image(at: url) else {
        Issue.record("\(url.lastPathComponent) missing", sourceLocation: sourceLocation)
        return
    }
    let last = image.width - 1
    #expect(hasAlphaChannel(image), "\(url.lastPathComponent) has no alpha channel", sourceLocation: sourceLocation)
    for (x, y) in [(0, 0), (last, 0), (0, last), (last, last)] {
        #expect(alpha(of: image, x: x, y: y) <= 8, "corner (\(x), \(y)) not transparent", sourceLocation: sourceLocation)
    }
    #expect(alpha(of: image, x: image.width / 2, y: image.height / 2) >= 247, "centre not opaque", sourceLocation: sourceLocation)
}

/// No alpha channel at all, so every pixel is opaque.
private func expectOpaque(_ url: URL, sourceLocation: SourceLocation = #_sourceLocation) {
    guard let image = image(at: url) else {
        Issue.record("\(url.lastPathComponent) missing", sourceLocation: sourceLocation)
        return
    }
    #expect(!hasAlphaChannel(image), "\(url.lastPathComponent) has an alpha channel", sourceLocation: sourceLocation)
}

/// Returns a fixed mask (or none) instead of asking Vision.
private struct FixedMask: ForegroundMasking {
    let mask: CGImage?
    func foregroundMask(for image: CGImage) async throws -> CGImage? { mask }
}

/// Answers in order, one answer per call: a mask, nil (no foreground), or an error.
private final class ScriptedMasker: ForegroundMasking {
    enum Answer: Sendable { case mask(CGImage), none, error }
    private let answers: Mutex<[Answer]>
    init(_ answers: [Answer]) { self.answers = Mutex(answers) }
    func foregroundMask(for image: CGImage) async throws -> CGImage? {
        struct VisionDown: Error {}
        switch answers.withLock({ $0.removeFirst() }) {
        case .mask(let mask): return mask
        case .none: return nil
        case .error: throw VisionDown()
        }
    }
}

/// A red disc on grey drawn in Display P3.
private func p3Subject(size: Int, alphaChannel: Bool) -> CGImage {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.displayP3)!,
        bitmapInfo: (alphaChannel ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
    )!
    context.setFillColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setFillColor(red: 1, green: 0, blue: 0.2, alpha: 1)
    context.fillEllipse(in: CGRect(x: size / 4, y: size / 4, width: size / 2, height: size / 2))
    return context.makeImage()!
}

/// A white disc on black, in the grey format a foreground mask uses.
private func discMask(size: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
    )!
    context.setFillColor(gray: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setFillColor(gray: 1, alpha: 1)
    context.fillEllipse(in: CGRect(x: size / 4, y: size / 4, width: size / 2, height: size / 2))
    return context.makeImage()!
}

@MainActor
@Suite("image-playground-extender/06 Background removal")
struct BackgroundRemovalTests {

    private func exported(_ pack: Pack, generator: SubjectGenerator = SubjectGenerator(), root: URL) async -> PackSession {
        let session = PackSession(pack: pack, generator: generator, outputRoot: root)
        await session.run()
        session.autoPickFirst = true
        await session.export()
        return session
    }

    @Test("image-playground-extender/06#AC1 with the switch on exported PNGs have transparent corners (real on-device Vision)")
    func switchOnCutsOut() async throws {
        let root = try TempRoot()
        defer { root.remove() }

        let session = await exported(makePack(removeBackground: true, sizes: [64, 256]), root: root.url)

        let folder = root.url.appending(path: "icons")
        #expect(session.exportResult?.failures == [])
        #expect(session.exportResult?.warnings == [])
        expectCutOut(folder.appending(path: "home-64.png"))
        expectCutOut(folder.appending(path: "home-256.png"))
        expectOpaque(folder.appending(path: "_raw/home.png")) // the Raw image is kept as generated
    }

    @Test("image-playground-extender/06#AC1 applying a foreground mask keeps the full size and makes the background transparent")
    func applyingMask() throws {
        let cut = try BackgroundRemover.applying(discMask(size: 512), to: subject(size: 512))
        #expect(cut.width == 512 && cut.height == 512)
        #expect(hasAlphaChannel(cut))
        #expect(alpha(of: cut, x: 0, y: 0) == 0)
        #expect(alpha(of: cut, x: 511, y: 511) == 0)
        #expect(alpha(of: cut, x: 256, y: 256) == 255)
    }

    @Test("image-playground-extender/06#AC1 the remover uses the mask it is given, end to end through the exporter")
    func injectedMaskThroughExporter() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(removeBackground: true, assets: ["blank"]) // Vision would find nothing here
        let exporter = PackExporter(processing: BackgroundRemover(masker: FixedMask(mask: discMask(size: 1024))))

        let result = try await exporter.export(pack, raws: ["blank": blank()], to: root.url)

        #expect(result.warnings == [])
        expectCutOut(root.url.appending(path: "icons/blank-128.png"))
    }

    @Test("image-playground-extender/06#AC2 with the switch off exported PNGs are fully opaque, even from an image with an alpha channel")
    func switchOffIsOpaque() async throws {
        let root = try TempRoot()
        defer { root.remove() }

        let session = await exported(
            makePack(removeBackground: false, sizes: [64, 256]), generator: SubjectGenerator(withAlphaChannel: true), root: root.url
        )

        let folder = root.url.appending(path: "icons")
        #expect(session.exportResult?.failures == [])
        expectOpaque(folder.appending(path: "home-64.png"))
        expectOpaque(folder.appending(path: "home-256.png"))
    }

    @Test("image-playground-extender/06#AC2 with the switch off the remover never asks for a mask")
    func switchOffSkipsMasking() async throws {
        struct Unreachable: ForegroundMasking {
            func foregroundMask(for image: CGImage) async throws -> CGImage? {
                Issue.record("masking ran with the switch off")
                return nil
            }
        }
        let processed = try await BackgroundRemover(masker: Unreachable())
            .process(subject(size: 64, withAlphaChannel: true), asset: Asset(name: "home", prompt: "a home", sizeOverride: nil), pack: makePack(removeBackground: false))
        #expect(processed.warning == nil)
        #expect(!hasAlphaChannel(processed.image))
    }

    @Test("image-playground-extender/06#AC3 turning the switch on and re-exporting uses _raw/ and calls the generator zero times")
    func switchOnReexport() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        _ = await exported(makePack(removeBackground: false), root: root.url)
        let folder = root.url.appending(path: "icons")
        expectOpaque(folder.appending(path: "home-128.png"))

        // The owner turns the switch on in the Pack file and reopens it: a new session that never generates.
        let generator = SubjectGenerator()
        let second = PackSession(pack: makePack(removeBackground: true), generator: generator, outputRoot: root.url)
        await second.reexport()

        #expect(generator.generateCalls == 0)
        #expect(second.exportResult?.failures == [])
        #expect(second.exportResult?.written == [folder.appending(path: "home-128.png")])
        expectCutOut(folder.appending(path: "home-128.png"))
    }

    @Test("image-playground-extender/06#AC4 an Asset with no foreground keeps its background with a warning; the others still export")
    func noForegroundWarns() async throws {
        let root = try TempRoot()
        defer { root.remove() }

        let session = await exported(makePack(removeBackground: true, assets: ["blank", "home"]), root: root.url)

        let folder = root.url.appending(path: "icons")
        #expect(session.exportResult?.failures == [])
        #expect(session.exportResult?.warnings == [AssetMessage(asset: "blank", message: BackgroundRemover.noForegroundWarning)])
        expectOpaque(folder.appending(path: "blank-128.png"))
        expectCutOut(folder.appending(path: "home-128.png"))
    }

    @Test("image-playground-extender/06#AC4 deterministic: with no foreground for one Asset it keeps its background with a warning; the others still cut out")
    func noForegroundScripted() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(removeBackground: true, assets: ["blank", "home"])
        let exporter = PackExporter(processing: BackgroundRemover(masker: ScriptedMasker([.none, .mask(discMask(size: 1024))])))

        let result = try await exporter.export(pack, raws: ["blank": blank(), "home": subject()], to: root.url)

        #expect(result.failures == [])
        #expect(result.warnings == [AssetMessage(asset: "blank", message: BackgroundRemover.noForegroundWarning)])
        expectOpaque(root.url.appending(path: "icons/blank-128.png"))
        expectCutOut(root.url.appending(path: "icons/home-128.png"))
    }

    @Test("image-playground-extender/06#AC4 if the foreground mask cannot be made, the Asset keeps its background with a warning")
    func maskingErrorKeepsBackground() async throws {
        let root = try TempRoot()
        defer { root.remove() }
        let pack = makePack(removeBackground: true, assets: ["home", "gear"])
        let exporter = PackExporter(processing: BackgroundRemover(masker: ScriptedMasker([.error, .mask(discMask(size: 1024))])))

        let result = try await exporter.export(pack, raws: ["home": subject(), "gear": subject()], to: root.url)

        #expect(result.failures == [])
        #expect(result.warnings.map(\.asset) == ["home"])
        #expect(result.warnings.first?.message.hasPrefix(BackgroundRemover.maskFailedWarning) == true)
        expectOpaque(root.url.appending(path: "icons/home-128.png"))
        expectCutOut(root.url.appending(path: "icons/gear-128.png"))
    }

    @Test("image-playground-extender/06 a Display P3 Raw keeps its colour space when cut out and when made opaque")
    func keepsWideGamut() throws {
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let cut = try BackgroundRemover.applying(discMask(size: 256), to: p3Subject(size: 256, alphaChannel: false))
        let flat = try BackgroundRemover.opaque(p3Subject(size: 256, alphaChannel: true))
        #expect(cut.colorSpace == p3)
        #expect(flat.colorSpace == p3)
    }

    @Test("image-playground-extender/06 the app's default exporter removes backgrounds with the Vision masker")
    func defaultWiring() {
        let remover = PackExporter().processing as? BackgroundRemover
        #expect(remover?.masker is VisionForegroundMasker)
    }
}
