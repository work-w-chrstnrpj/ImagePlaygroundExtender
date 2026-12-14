import Foundation
import Testing
@testable import ImagePlaygroundExtender

/// A presenter with short times; its Done button answers from `results` (the last one repeats).
@MainActor
private func presenter(_ results: [ImagePlaygroundPresenter.AcceptResult], presses: ((Int) -> Void)? = nil) -> ImagePlaygroundPresenter {
    let presenter = ImagePlaygroundPresenter()
    presenter.pollInterval = .milliseconds(10)
    presenter.autoAcceptTimeout = .milliseconds(400)
    presenter.doneSearchGrace = .milliseconds(100)
    var left = results
    var count = 0
    presenter.acceptHandler = {
        count += 1
        presses?(count)
        return left.count > 1 ? left.removeFirst() : (left.first ?? .notFound)
    }
    return presenter
}

private let request = GenerationRequest(prompts: ["s", "a gear"], count: 1, autoAccept: true)

@MainActor
private func waitForWindow(_ presenter: ImagePlaygroundPresenter) async -> ImagePlaygroundPresenter.Request {
    while presenter.current == nil { await Task.yield() }
    return presenter.current!
}

@MainActor
@Suite("image-playground-extender/21 Auto-accept when Done cannot be found", .timeLimit(.minutes(1)))
struct DoneNotFoundTests {
    @Test("image-playground-extender/21#AC1 Done not found: the owner is told, and with no image in time the Asset times out, saying why")
    func timesOutWithReason() async throws {
        let presenter = presenter([.notFound])
        let waiting = Task { () async -> ImageGenerationError? in
            do throws(ImageGenerationError) { _ = try await presenter.image(for: request); return nil } catch { return error }
        }
        _ = await waitForWindow(presenter)
        try await Task.sleep(for: .milliseconds(200)) // past the search grace, before the time limit
        #expect(presenter.note?.contains("Done") == true)
        #expect(presenter.current != nil) // still open for the owner
        let error = await waiting.value
        guard case .timedOut(let reason)? = error else {
            Issue.record("expected a time-out, got \(String(describing: error))")
            return
        }
        #expect(reason.contains("No image within 0.4s"))
        #expect(reason.contains("Done"))
        #expect(presenter.current == nil)
        #expect(presenter.note == nil)
    }

    @Test("image-playground-extender/21#AC3 Done that shows up late is still pressed")
    func lateDoneIsPressed() async throws {
        var pressedAt = 0
        let results: [ImagePlaygroundPresenter.AcceptResult] = Array(repeating: .notFound, count: 15) + [.pressed]
        let presenter = presenter(results) { count in if count == 16 { pressedAt = count } }
        let waiting = Task { try await presenter.image(for: request) }
        let shown = await waitForWindow(presenter)
        while pressedAt == 0 { try await Task.sleep(for: .milliseconds(5)) }
        presenter.complete(shown.id, url: URL(filePath: "/tmp/late.png"))
        #expect(try await waiting.value == URL(filePath: "/tmp/late.png"))
    }

    @Test("image-playground-extender/21#AC3 the owner can still click Done while Extender cannot find it")
    func ownerClicksDone() async throws {
        let presenter = presenter([.notFound])
        let waiting = Task { try await presenter.image(for: request) }
        let shown = await waitForWindow(presenter)
        try await Task.sleep(for: .milliseconds(200))
        presenter.complete(shown.id, url: URL(filePath: "/tmp/owner.png"))
        #expect(try await waiting.value == URL(filePath: "/tmp/owner.png"))
    }

    @Test("image-playground-extender/21#AC2 two Assets in a row with Done not found stop the run at the daily limit; the rest are queued")
    func stopsAtLimit() async throws {
        let presenter = presenter([.notFound])
        let generator = WindowImageGenerator(presenter: presenter, isAvailable: { true }, settleDelay: .zero)
        let names = ["sun", "cloud", "moon"]
        let pack = Pack(
            name: "plush", stylePrompt: "plush icon", referenceImageURL: nil, sizes: [64], removeBackground: false,
            assets: names.map { Asset(name: $0, prompt: "a \($0)", sizeOverride: nil) },
            id: UUID()
        )
        let output = FileManager.default.temporaryDirectory.appending(path: "ipe-21-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: output) }
        let session = PackSession(pack: pack, generator: generator, outputRoot: output)
        var queued: [String]?
        session.onDailyLimit = { queued = $0 }
        await session.run(autoAccept: true)
        #expect(session.isRunning == false)
        #expect(queued == names)
        for asset in session.pack.assets { #expect(session.state(for: asset) == .pending) }
    }
}
