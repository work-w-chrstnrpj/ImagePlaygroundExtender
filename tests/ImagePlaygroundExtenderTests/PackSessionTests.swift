import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

/// A scripted `ImageGenerating`: records every request, returns `request.count` synthetic images,
/// and can fail, report unavailable, or wait at a gate for a chosen Asset prompt.
private final class ScriptedGenerator: ImageGenerating {
    enum Behavior: Sendable {
        case fail(ImageGenerationError)
        /// Announce on `started`, then wait until the gate opens or the task is cancelled.
        case block
    }

    private let recorded = Mutex<[GenerationRequest]>([])
    private let availability: ImageGenerationError?
    private let behaviors: [String: Behavior]
    private let gate: AsyncStream<Void>
    /// Held and never yielded to, so the gate stays shut; only cancellation ends the wait.
    private let gateContinuation: AsyncStream<Void>.Continuation
    private let startedContinuation: AsyncStream<String>.Continuation
    /// Yields the Asset prompt of each request as it starts.
    let started: AsyncStream<String>

    init(unavailable: ImageGenerationError? = nil, behaviors: [String: Behavior] = [:]) {
        self.availability = unavailable
        self.behaviors = behaviors
        (gate, gateContinuation) = AsyncStream.makeStream()
        (started, startedContinuation) = AsyncStream.makeStream()
    }

    var requests: [GenerationRequest] { recorded.withLock { $0 } }

    func checkAvailability() async throws(ImageGenerationError) {
        if let availability { throw availability }
    }

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        recorded.withLock { $0.append(request) }
        let assetPrompt = request.prompts.last ?? ""
        startedContinuation.yield(assetPrompt)
        switch behaviors[assetPrompt] {
        case .fail(let error):
            throw error
        case .block:
            for await _ in gate {}
            throw .cancelled
        case nil:
            return (0..<request.count).map { _ in solidImage() }
        }
    }
}

/// Delegates to `first` until `switchOver()`, then to `then`; for re-run tests.
private final class SwitchingGenerator: ImageGenerating {
    private let first: ScriptedGenerator
    private let then: ScriptedGenerator
    private let switched = Mutex(false)

    init(first: ScriptedGenerator, then: ScriptedGenerator) {
        self.first = first
        self.then = then
    }

    func switchOver() { switched.withLock { $0 = true } }
    private var current: ScriptedGenerator { switched.withLock { $0 } ? then : first }

    func checkAvailability() async throws(ImageGenerationError) { try await current.checkAvailability() }
    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        try await current.generate(request)
    }
}

private func solidImage() -> CGImage {
    let context = CGContext(
        data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: 1, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    return context.makeImage()!
}

private func makePack(assets: [(String, String)] = [("home", "a house"), ("gear", "a gear"), ("bolt", "a bolt")]) -> Pack {
    Pack(
        name: "test-pack",
        stylePrompt: "neon cyberpunk icon",
        referenceImageURL: nil,
        sizes: [64],
        removeBackground: false,
        assets: assets.map { Asset(name: $0.0, prompt: $0.1, sizeOverride: nil) },
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
    )
}

@MainActor
@Suite("image-playground-extender/04 Pack session", .timeLimit(.minutes(1)))
struct PackSessionTests {

    @Test("image-playground-extender/04#AC1 running a Pack requests 4 Candidates per Asset combining Style and Asset prompts")
    func requestsFourPerAssetWithBothPrompts() async {
        let pack = makePack()
        let fake = ScriptedGenerator()
        let session = PackSession(pack: pack, generator: fake)

        await session.run()

        #expect(fake.requests.count == pack.assets.count)
        for (request, asset) in zip(fake.requests, pack.assets) {
            #expect(request.count == 4)
            #expect(request.prompts == ["neon cyberpunk icon", asset.prompt])
        }
        for asset in pack.assets {
            #expect(session.candidates(for: asset).count == 4)
        }
    }

    @Test("image-playground-extender/04#AC2 every request uses low variety and personalization disabled")
    func lowVarietyNoPersonalization() async {
        let fake = ScriptedGenerator()
        let session = PackSession(pack: makePack(), generator: fake)

        await session.run()

        #expect(!fake.requests.isEmpty)
        #expect(fake.requests.allSatisfy { $0.variety == .low && $0.personalization == .disabled })
    }

    @Test("image-playground-extender/04#AC3 one failing Asset shows its error and the others still complete")
    func failureIsIsolated() async {
        let pack = makePack()
        let fake = ScriptedGenerator(behaviors: ["a gear": .fail(.failed("boom"))])
        let session = PackSession(pack: pack, generator: fake)

        await session.run()

        #expect(fake.requests.count == 3)
        #expect(session.candidates(for: pack.assets[0]).count == 4)
        #expect(session.state(for: pack.assets[1]) == .failed("Image generation failed: boom"))
        #expect(session.candidates(for: pack.assets[2]).count == 4)
        #expect(session.message == nil)
    }

    @Test("image-playground-extender/04#AC4 cancelling stops further generation and keeps Candidates already produced")
    func cancelKeepsProducedCandidates() async {
        let pack = makePack()
        let fake = ScriptedGenerator(behaviors: ["a gear": .block])
        let session = PackSession(pack: pack, generator: fake)

        let run = Task { await session.run() }
        for await prompt in fake.started where prompt == "a gear" { break }
        #expect(session.isRunning)
        #expect(session.state(for: pack.assets[1]) == .generating)

        session.cancel()
        await run.value

        #expect(fake.requests.count == 2) // "a bolt" was never requested
        #expect(session.candidates(for: pack.assets[0]).count == 4)
        #expect(session.state(for: pack.assets[1]) == .cancelled)
        #expect(session.state(for: pack.assets[2]) == .cancelled)
        #expect(!session.isRunning)
    }

    @Test("image-playground-extender/04#AC5 an unavailable model gives a message and no run starts")
    func unavailableBeforeRun() async {
        let pack = makePack()
        let fake = ScriptedGenerator(unavailable: .unavailable)
        let session = PackSession(pack: pack, generator: fake)

        await session.run()

        #expect(fake.requests.isEmpty)
        #expect(session.message == ImageGenerationError.unavailable.localizedDescription)
        #expect(session.message?.contains("unavailable") == true)
        #expect(pack.assets.allSatisfy { session.state(for: $0) == .pending })
    }

    @Test("image-playground-extender/04#AC5 if the model becomes unavailable mid-run the run stops with one message")
    func unavailableDuringRun() async {
        let pack = makePack()
        let fake = ScriptedGenerator(behaviors: ["a gear": .fail(.unavailable)])
        let session = PackSession(pack: pack, generator: fake)

        await session.run()

        #expect(fake.requests.count == 2)
        #expect(session.message == ImageGenerationError.unavailable.localizedDescription)
        #expect(session.candidates(for: pack.assets[0]).count == 4)
        #expect(session.state(for: pack.assets[1]) == .pending)
        #expect(session.state(for: pack.assets[2]) == .pending)
    }

    @Test("image-playground-extender/04#AC5 an unavailable model on a re-run keeps the earlier Candidates")
    func unavailableRerunKeepsCandidates() async {
        let pack = makePack()
        let available = ScriptedGenerator()
        let unavailable = ScriptedGenerator(unavailable: .unavailable)
        let switching = SwitchingGenerator(first: available, then: unavailable)
        let session = PackSession(pack: pack, generator: switching)
        await session.run()
        let before = session.candidates(for: pack.assets[0])
        #expect(before.count == 4)

        switching.switchOver()
        await session.run(all: true)   // every Asset is checked (ticket 17), so a re-run is Regenerate all

        #expect(session.message == ImageGenerationError.unavailable.localizedDescription)
        #expect(session.candidates(for: pack.assets[0]) == before)
    }

    @Test("image-playground-extender/04#AC6 the session exposes each Asset's Candidates for the grid")
    func exposesCandidatesPerAsset() async {
        let pack = makePack(assets: [("home", "a house"), ("gear", "a gear")])
        let session = PackSession(pack: pack, generator: ScriptedGenerator())
        #expect(session.candidates(for: pack.assets[0]).isEmpty)

        await session.run()

        let home = session.candidates(for: pack.assets[0])
        let gear = session.candidates(for: pack.assets[1])
        #expect(home.count == 4 && gear.count == 4)
        #expect(Set(home.map(\.id) + gear.map(\.id)).count == 8) // Unique ids, so a pick can name one.
        #expect(home.allSatisfy { $0.image.width == 8 })
    }

    @Test("image-playground-extender/04 the reference image is passed through on every request")
    func passesReferenceImage() async {
        let base = makePack()
        let reference = URL(fileURLWithPath: "/tmp/ref.png")
        let pack = Pack(
            name: base.name, stylePrompt: base.stylePrompt, referenceImageURL: reference, sizes: base.sizes,
            removeBackground: false, assets: base.assets, id: base.id
        )
        let fake = ScriptedGenerator()

        await PackSession(pack: pack, generator: fake).run()

        #expect(fake.requests.allSatisfy { $0.referenceImageURL == reference })
    }

    // Smoke test only: proves the run view constructs before and after a run. The grid's look is a manual check.
    @Test("image-playground-extender/04#AC6 smoke: the run view constructs before and after a run")
    func runViewBuilds() async {
        let session = PackSession(pack: makePack(), generator: ScriptedGenerator(behaviors: ["a gear": .fail(.failed("x"))]))
        _ = RunView(session: session).body
        await session.run()
        _ = RunView(session: session).body
    }
}

@MainActor
@Suite("image-playground-extender/09 queue, skip and Generate another", .timeLimit(.minutes(1)))
struct PackSessionQueueTests {

    @Test("image-playground-extender/09#AC3 the queue lists Assets still to generate and empties as each finishes")
    func queueShrinks() async {
        let pack = makePack()
        let fake = ScriptedGenerator(behaviors: ["a gear": .block])
        let session = PackSession(pack: pack, generator: fake)
        #expect(session.queue.isEmpty)

        let run = Task { await session.run() }
        for await prompt in fake.started where prompt == "a gear" { break }
        #expect(session.queue.map(\.name) == ["gear", "bolt"])

        session.cancel()
        await run.value
        #expect(session.queue.isEmpty)
    }

    @Test("image-playground-extender/09#AC3 a failed Asset leaves the queue too")
    func failedLeavesQueue() async {
        let fake = ScriptedGenerator(behaviors: ["a house": .fail(.failed("x"))])
        let session = PackSession(pack: makePack(), generator: fake)
        await session.run()
        #expect(session.queue.isEmpty)
    }

    @Test("image-playground-extender/09#AC4 cancelling the window skips only that Asset and the run moves on")
    func windowCancelSkips() async {
        let pack = makePack()
        let fake = ScriptedGenerator(behaviors: ["a gear": .fail(.cancelled)])
        let session = PackSession(pack: pack, generator: fake)

        await session.run()

        #expect(session.state(for: pack.assets[1]) == .skipped)
        #expect(session.candidates(for: pack.assets[0]).count == 4)
        #expect(session.candidates(for: pack.assets[2]).count == 4)
        #expect(session.message == nil)
    }

    @Test("image-playground-extender/09#AC5 Generate another adds Candidates and keeps earlier ones and the pick")
    func generateAnotherAppends() async throws {
        let pack = makePack()
        let fake = ScriptedGenerator()
        let session = PackSession(pack: pack, generator: fake)
        await session.run()
        let first = try #require(session.candidates(for: pack.assets[0]).last)
        session.pick(first, for: pack.assets[0])

        await session.generateMore(for: pack.assets[0])

        #expect(session.candidates(for: pack.assets[0]).count == 8)
        #expect(session.selectedCandidate(for: pack.assets[0]) == first)
        #expect(session.candidates(for: pack.assets[1]).count == 4)
        #expect(fake.requests.last?.prompts == ["neon cyberpunk icon", "a house"])
        #expect(!session.isRunning)
    }

    @Test("image-playground-extender/09#AC5 cancelling Generate another keeps the earlier Candidates")
    func generateAnotherCancelled() async {
        let pack = makePack()
        let session = PackSession(pack: pack, generator: SwitchingGeneratorForMore())
        await session.run()
        await session.generateMore(for: pack.assets[0])
        #expect(session.candidates(for: pack.assets[0]).count == 4)
        #expect(session.state(for: pack.assets[0]).candidates.count == 4)
        #expect(session.message == nil)
    }

    @Test("image-playground-extender/09#AC5 Generate another works on a skipped Asset")
    func generateAnotherOnSkipped() async {
        let pack = makePack()
        let session = PackSession(pack: pack, generator: ScriptedGenerator(behaviors: ["a gear": .fail(.cancelled)]))
        await session.run()
        #expect(session.state(for: pack.assets[1]) == .skipped)
        await session.generateMore(for: pack.assets[0])
        #expect(session.candidates(for: pack.assets[0]).count == 8)
    }
}

/// Returns 4 images on the first call per prompt, then reports the window cancelled.
private final class SwitchingGeneratorForMore: ImageGenerating {
    private let seen = Mutex<Set<String>>([])
    func checkAvailability() async throws(ImageGenerationError) {}
    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        let prompt = request.prompts.last ?? ""
        let firstTime = seen.withLock { $0.insert(prompt).inserted }
        guard firstTime else { throw .cancelled }
        return (0..<request.count).map { _ in solidImage() }
    }
}
