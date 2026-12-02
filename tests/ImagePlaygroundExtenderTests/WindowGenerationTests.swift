import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

private func pinkImage(width: Int = 12, height: Int = 10) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: 1, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

private let request = GenerationRequest(
    prompts: ["neon icon", "a gear"], style: .illustration, count: 4, variety: .low, personalization: .disabled
)

/// Waits until the presenter shows a window (a pending request).
@MainActor
private func waitForWindow(_ presenter: ImagePlaygroundPresenter) async -> ImagePlaygroundPresenter.Request {
    while presenter.current == nil { await Task.yield() }
    return presenter.current!
}

@MainActor
@Suite("image-playground-extender/09 Image Playground window bridge", .timeLimit(.minutes(1)))
struct ImagePlaygroundPresenterTests {

    @Test("image-playground-extender/09#AC2 asking for an image shows a window with the request and returns the accepted file")
    func completes() async throws {
        let presenter = ImagePlaygroundPresenter()
        let url = URL(filePath: "/tmp/accepted.png")
        let waiting = Task { try await presenter.image(for: request) }

        let shown = await waitForWindow(presenter)
        #expect(shown.generation == request)
        presenter.complete(shown.id, url: url)

        #expect(try await waiting.value == url)
        #expect(presenter.current == nil)
    }

    @Test("image-playground-extender/09#AC4 cancelling the window throws cancelled and closes it")
    func windowCancel() async {
        let presenter = ImagePlaygroundPresenter()
        let waiting = Task { () async -> ImageGenerationError? in
            do throws(ImageGenerationError) { _ = try await presenter.image(for: request); return nil } catch { return error }
        }
        let shown = await waitForWindow(presenter)
        presenter.cancel(shown.id)
        #expect(await waiting.value == .cancelled)
        #expect(presenter.current == nil)
    }

    @Test("image-playground-extender/09#AC4 the window closing without an image counts as cancel; after an image it does nothing")
    func dismissed() async throws {
        let presenter = ImagePlaygroundPresenter()
        let first = Task { () async -> ImageGenerationError? in
            do throws(ImageGenerationError) { _ = try await presenter.image(for: request); return nil } catch { return error }
        }
        let shown = await waitForWindow(presenter)
        presenter.dismissed(shown.id)
        #expect(await first.value == .cancelled)

        let url = URL(filePath: "/tmp/x.png")
        let second = Task { try await presenter.image(for: request) }
        let next = await waitForWindow(presenter)
        #expect(next.id != shown.id)
        presenter.complete(next.id, url: url)
        presenter.dismissed(next.id)
        presenter.dismissed(shown.id) // stale id: ignored
        #expect(try await second.value == url)
    }

    @Test("image-playground-extender/09#AC4 the main Cancel (task cancellation) closes the window and throws cancelled")
    func taskCancel() async {
        let presenter = ImagePlaygroundPresenter()
        let waiting = Task { () async -> ImageGenerationError? in
            do throws(ImageGenerationError) { _ = try await presenter.image(for: request); return nil } catch { return error }
        }
        _ = await waitForWindow(presenter)
        waiting.cancel()
        #expect(await waiting.value == .cancelled)
        #expect(presenter.current == nil)
    }

    @Test("image-playground-extender/09#AC4 a task already cancelled never shows a window")
    func alreadyCancelled() async {
        let presenter = ImagePlaygroundPresenter()
        let waiting = Task { () async -> ImageGenerationError? in
            withUnsafeCurrentTask { $0?.cancel() }
            do throws(ImageGenerationError) { _ = try await presenter.image(for: request); return nil } catch { return error }
        }
        #expect(await waiting.value == .cancelled)
        #expect(presenter.current == nil)
    }
}

@MainActor
@Suite("image-playground-extender/09 window generator", .timeLimit(.minutes(1)))
struct WindowImageGeneratorTests {

    @Test("image-playground-extender/09#AC2 the accepted file becomes one Candidate image")
    func loadsAcceptedImage() async throws {
        let presenter = ImagePlaygroundPresenter()
        let generator = WindowImageGenerator(presenter: presenter, isAvailable: { true }, settleDelay: .zero)
        let file = FileManager.default.temporaryDirectory.appending(path: "ipe-09-\(UUID()).png")
        try PNGWriter.write(pinkImage(), to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let waiting = Task { try await generator.generate(request) }
        let shown = await waitForWindow(presenter)
        presenter.complete(shown.id, url: file)
        let images = try await waiting.value

        #expect(images.count == 1)
        #expect(images.first?.width == 12)
        #expect(images.first?.height == 10)
    }

    @Test("image-playground-extender/09#AC2 an unreadable file is a failure, not a crash")
    func unreadableFile() async {
        let presenter = ImagePlaygroundPresenter()
        let generator = WindowImageGenerator(presenter: presenter, isAvailable: { true }, settleDelay: .zero)
        let waiting = Task { () async -> ImageGenerationError? in
            do throws(ImageGenerationError) { _ = try await generator.generate(request); return nil } catch { return error }
        }
        let shown = await waitForWindow(presenter)
        presenter.complete(shown.id, url: URL(filePath: "/nonexistent/\(UUID()).png"))
        guard case .failed = await waiting.value else { Issue.record("expected .failed"); return }
    }

    @Test("image-playground-extender/09#AC1 the window generator is unavailable when Image Playground is not")
    func unavailable() async {
        let generator = WindowImageGenerator(presenter: ImagePlaygroundPresenter(), isAvailable: { false })
        await #expect(throws: ImageGenerationError.unavailable) { try await generator.checkAvailability() }
        let available = WindowImageGenerator(presenter: ImagePlaygroundPresenter(), isAvailable: { true })
        await #expect(throws: Never.self) { try await available.checkAvailability() }
    }
}

/// Counts calls and either returns one image or throws a fixed error.
private final class CountingGenerator: ImageGenerating {
    private let error: ImageGenerationError?
    private let calls = Mutex(0)
    init(error: ImageGenerationError? = nil) { self.error = error }
    var count: Int { calls.withLock { $0 } }
    func checkAvailability() async throws(ImageGenerationError) {
        if let error { throw error }
    }
    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        calls.withLock { $0 += 1 }
        if let error { throw error }
        return [pinkImage()]
    }
}

@Suite("image-playground-extender/09 fallback generator")
struct FallbackGeneratorTests {

    @Test("image-playground-extender/09#AC1 the batch generator is used when it is available")
    func primaryWhenAvailable() async throws {
        let primary = CountingGenerator(), fallback = CountingGenerator()
        let generator = FallbackGenerator(primary: primary, fallback: fallback)
        try await generator.checkAvailability()
        _ = try await generator.generate(request)
        #expect(primary.count == 1)
        #expect(fallback.count == 0)
    }

    @Test("image-playground-extender/09#AC1 the window is used when the batch generator is unavailable")
    func fallbackWhenUnavailable() async throws {
        let primary = CountingGenerator(error: .unavailable), fallback = CountingGenerator()
        let generator = FallbackGenerator(primary: primary, fallback: fallback)
        try await generator.checkAvailability()
        let images = try await generator.generate(request)
        #expect(images.count == 1)
        #expect(fallback.count == 1)
    }

    @Test("image-playground-extender/09#AC1 Generate is refused only when neither is available")
    func bothUnavailable() async {
        let generator = FallbackGenerator(primary: CountingGenerator(error: .unavailable), fallback: CountingGenerator(error: .unavailable))
        await #expect(throws: ImageGenerationError.unavailable) { try await generator.checkAvailability() }
    }

    @Test("image-playground-extender/09#AC1 other batch errors are reported, not hidden behind the window")
    func otherErrorsPropagate() async {
        let fallback = CountingGenerator()
        let generator = FallbackGenerator(primary: CountingGenerator(error: .failed("boom")), fallback: fallback)
        await #expect(throws: ImageGenerationError.failed("boom")) { _ = try await generator.generate(request) }
        #expect(fallback.count == 0)
    }
}

@MainActor
@Suite("image-playground-extender/09 window Candidates export", .timeLimit(.minutes(1)))
struct WindowCandidateExportTests {

    @Test("image-playground-extender/09#AC6 a Candidate from the window is picked and exported like any other")
    func exportsWindowCandidate() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ipe-09-export-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "accepted.png")
        try PNGWriter.write(pinkImage(width: 128, height: 128), to: file)

        let presenter = ImagePlaygroundPresenter()
        let generator = FallbackGenerator(
            primary: CountingGenerator(error: .unavailable),
            fallback: WindowImageGenerator(presenter: presenter, isAvailable: { true }, settleDelay: .zero)
        )
        let pack = Pack(
            name: "window-pack", stylePrompt: "neon icon", referenceImageURL: nil, sizes: [64],
            removeBackground: false, assets: [Asset(name: "gear", prompt: "a gear", sizeOverride: nil)], id: UUID()
        )
        let session = PackSession(pack: pack, generator: generator, outputRoot: root)

        let run = Task { await session.run() }
        let shown = await waitForWindow(presenter)
        #expect(shown.generation.prompts == ["neon icon", "a gear"])
        presenter.complete(shown.id, url: file)
        await run.value

        let candidate = try #require(session.candidates(for: pack.assets[0]).first)
        session.pick(candidate, for: pack.assets[0])
        await session.export()

        #expect(session.exportError == nil)
        let folder = root.appending(path: "window-pack")
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "_raw/gear.png").path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "gear-64.png").path))
    }
}
