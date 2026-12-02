import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

/// Records every request and returns `request.count` tiny images.
private final class RecordingGenerator: ImageGenerating {
    private let recorded = Mutex<[GenerationRequest]>([])
    var requests: [GenerationRequest] { recorded.withLock { $0 } }

    func checkAvailability() async throws(ImageGenerationError) {}

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        recorded.withLock { $0.append(request) }
        return (0..<request.count).map { _ in tinyImage() }
    }
}

private func tinyImage() -> CGImage {
    let context = CGContext(
        data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: 0, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
    return context.makeImage()!
}

/// Writes a Pack file (and, when asked, a real PNG reference image next to it) into a fresh temp folder.
private func writePack(withReference: Bool) throws -> (pack: URL, folder: URL) {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("ReferenceImageTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var reference = ""
    if withReference {
        try PNGWriter.write(tinyImage(), to: folder.appendingPathComponent("anchor.png"))
        reference = #""referenceImage": "anchor.png","#
    }
    let json = """
    { "name": "neon", "stylePrompt": "neon cyberpunk icon", \(reference) "sizes": [64],
      "assets": [ { "name": "home", "prompt": "a house" }, { "name": "gear", "prompt": "a gear" }, { "name": "bolt", "prompt": "a bolt" } ] }
    """
    let url = folder.appendingPathComponent("neon.json")
    try Data(json.utf8).write(to: url)
    return (url, folder)
}

@MainActor
@Suite("image-playground-extender/07 reference image")
struct ReferenceImageTests {

    @Test("image-playground-extender/07#AC1 with a reference image every request carries it as an image concept")
    func referenceImageOnEveryRequest() async throws {
        let (packURL, folder) = try writePack(withReference: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pack = try PackLoader.load(from: packURL)
        let fake = RecordingGenerator()

        await PackSession(pack: pack, generator: fake).run()

        let expected = folder.appendingPathComponent("anchor.png").standardizedFileURL
        #expect(fake.requests.count == pack.assets.count)
        for request in fake.requests {
            #expect(request.referenceImageURL?.standardizedFileURL == expected)
            // The real adapter turns it into one image concept after the text concepts.
            let concepts = try ImageCreatorGenerator.concepts(for: request)
            #expect(concepts.count == request.prompts.count + 1)
        }
    }

    @Test("image-playground-extender/07#AC2 without a reference image no image concept is sent")
    func noReferenceImageNoConcept() async throws {
        let (packURL, folder) = try writePack(withReference: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pack = try PackLoader.load(from: packURL)
        let fake = RecordingGenerator()

        await PackSession(pack: pack, generator: fake).run()

        #expect(fake.requests.count == pack.assets.count)
        for request in fake.requests {
            #expect(request.referenceImageURL == nil)
            let concepts = try ImageCreatorGenerator.concepts(for: request)
            #expect(concepts.count == request.prompts.count)
        }
    }
}
