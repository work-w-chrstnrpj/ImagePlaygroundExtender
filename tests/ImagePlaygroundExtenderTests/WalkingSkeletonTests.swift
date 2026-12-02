import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import ImagePlaygroundExtender

/// A fake generator that records the request and returns or throws what it was given.
private final class FakeGenerator: ImageGenerating, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [GenerationRequest] = []
    private let result: Result<[CGImage], ImageGenerationError>

    init(result: Result<[CGImage], ImageGenerationError>) {
        self.result = result
    }

    var requests: [GenerationRequest] {
        lock.withLock { recorded }
    }

    func checkAvailability() async throws(ImageGenerationError) {}

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        lock.withLock { recorded.append(request) }
        return try result.get()
    }
}

/// A synthetic opaque image, so no test depends on the model.
private func syntheticImage(width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: 0.2, green: 0.8, blue: 0.9, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

private func temporaryPNGURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("ipe-tests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("nested/out.png")
}

private func readPNG(at url: URL) -> (type: String, width: Int, height: Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let type = CGImageSourceGetType(source) as String?,
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    return (type, image.width, image.height)
}

@Suite("image-playground-extender/02 walking skeleton")
@MainActor
struct WalkingSkeletonTests {

    @Test("image-playground-extender/02#AC1 the walking skeleton runs against any ImageGenerating and sends one prompt")
    func skeletonUsesTheProtocol() async throws {
        let fake = FakeGenerator(result: .success([syntheticImage(width: 64, height: 48)]))
        let output = temporaryPNGURL()
        let model = WalkingSkeletonModel(generator: fake, outputURL: output)

        await model.generate()

        #expect(fake.requests.count == 1)
        let request = try #require(fake.requests.first)
        #expect(!request.prompts.isEmpty)
        #expect(request.count == 1)
        #expect(model.state == .saved(output, width: 64, height: 48))
    }

    @Test("image-playground-extender/02#AC2 the generated image is written as a PNG with its pixel size")
    func skeletonWritesPNG() async throws {
        let fake = FakeGenerator(result: .success([syntheticImage(width: 64, height: 48)]))
        let output = temporaryPNGURL()
        let model = WalkingSkeletonModel(generator: fake, outputURL: output)

        await model.generate()

        let written = try #require(readPNG(at: output))
        #expect(written.type == "public.png")
        #expect(written.width == 64)
        #expect(written.height == 48)
    }

    @Test("image-playground-extender/02#AC2 the PNG writer creates missing folders and keeps the pixel size")
    func pngWriterRoundTrips() throws {
        let output = temporaryPNGURL()
        try PNGWriter.write(syntheticImage(width: 10, height: 20), to: output)

        let written = try #require(readPNG(at: output))
        #expect(written.type == "public.png")
        #expect(written.width == 10)
        #expect(written.height == 20)
    }

    @Test("image-playground-extender/02#AC4 an unavailable model surfaces as the distinct unavailable error")
    func unavailableSurfacesDistinctly() async {
        let fake = FakeGenerator(result: .failure(.unavailable))
        let output = temporaryPNGURL()
        let model = WalkingSkeletonModel(generator: fake, outputURL: output)

        await model.generate()

        #expect(model.state == .failed(.unavailable))
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }

    @Test("image-playground-extender/02#AC4 an empty result is reported as a failure, not a crash")
    func emptyResultFails() async {
        let fake = FakeGenerator(result: .success([]))
        let model = WalkingSkeletonModel(generator: fake, outputURL: temporaryPNGURL())

        await model.generate()

        guard case .failed(.failed) = model.state else {
            Issue.record("expected .failed(.failed), got \(model.state)")
            return
        }
    }
}
