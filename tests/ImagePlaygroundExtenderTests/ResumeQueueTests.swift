import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import ImagePlaygroundExtender

private func makeImage() -> CGImage {
    let context = CGContext(
        data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: 0.3, green: 0.6, blue: 0.9, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    return context.makeImage()!
}

/// Makes images until its allowance is used up, then answers like the Image Playground window at the daily limit.
private final class CappedGenerator: ImageGenerating {
    private let state: Mutex<(left: Int, prompts: [String])>
    /// The error once the allowance is used up.
    let limitError: ImageGenerationError
    init(allowance: Int, limitError: ImageGenerationError = .dailyLimit) {
        state = Mutex((allowance, []))
        self.limitError = limitError
    }
    private let hook = Mutex<(@Sendable () async -> Void)?>(nil)
    var prompts: [String] { state.withLock { $0.prompts } }
    func refill(_ allowance: Int) { state.withLock { $0.left = allowance } }
    /// Runs `action` at the start of every later request (to cancel a run part-way).
    func onGenerate(_ action: @escaping @Sendable () async -> Void) { hook.withLock { $0 = action } }
    func checkAvailability() async throws(ImageGenerationError) {}
    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        if let action = hook.withLock({ $0 }) { await action() }
        let allowed = state.withLock { state -> Bool in
            state.prompts.append(request.prompts.last ?? "")
            guard state.left > 0 else { return false }
            state.left -= 1
            return true
        }
        guard allowed else { throw limitError }
        return [makeImage()]
    }
}

private func pack(_ names: [String], prompt: (String) -> String = { "a \($0)" }) -> Pack {
    Pack(
        name: "plush", stylePrompt: "plush icon", referenceImageURL: nil, sizes: [64], removeBackground: false,
        assets: names.map { Asset(name: $0, prompt: prompt($0), sizeOverride: nil) },
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000018")!
    )
}

private let five = ["home", "gear", "bolt", "star", "moon"]

private struct Sandbox {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ipe-18-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
    var images: URL { url.appending(path: "images", directoryHint: .isDirectory) }
    var output: URL { url.appending(path: "out", directoryHint: .isDirectory) }
    var presets: URL { url.appending(path: "presets", directoryHint: .isDirectory) }
}

@MainActor
private func session(_ sandbox: Sandbox, _ generator: any ImageGenerating, names: [String] = five, prompt: @escaping (String) -> String = { "a \($0)" }) -> PackSession {
    PackSession(
        pack: pack(names, prompt: prompt), generator: generator, outputRoot: sandbox.output,
        candidateStore: CandidateStore(folder: sandbox.images)
    )
}

// MARK: - AC1 how the limit reaches Extender

@MainActor
@Suite("image-playground-extender/18 Daily limit in the Image Playground window", .timeLimit(.minutes(1)))
struct DailyLimitWindowTests {
    @Test("image-playground-extender/18#AC1 no image in time is a time-out (how the limit shows), worded as before")
    func timeOut() async {
        let presenter = ImagePlaygroundPresenter()
        presenter.pollInterval = .milliseconds(10)
        presenter.autoAcceptTimeout = .milliseconds(400)
        presenter.doneSearchGrace = .seconds(5)
        presenter.acceptHandler = { .notReady }
        let error = await Task { () async -> ImageGenerationError? in
            do throws(ImageGenerationError) {
                _ = try await presenter.image(for: GenerationRequest(prompts: ["s", "a gear"], autoAccept: true))
                return nil
            } catch { return error }
        }.value
        #expect(error == .timedOut("No image within 0.4s"))
        #expect(error?.localizedDescription == "Image generation failed: No image within 0.4s")
        #expect(presenter.current == nil)
    }
}

// MARK: - AC2 images last

@MainActor
@Suite("image-playground-extender/18 Images are kept on disk", .timeLimit(.minutes(1)))
struct KeptImagesTests {
    @Test("image-playground-extender/18#AC2 images a run made are there after a restart, with the pick, and the Assets stay checked")
    func survivesRestart() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let first = session(sandbox, CappedGenerator(allowance: 2))
        await first.run()
        let gear = first.pack.assets[1]
        first.pick(first.candidates(for: gear)[0], for: gear)

        let second = session(sandbox, CappedGenerator(allowance: 0))
        #expect(second.candidates(for: second.pack.assets[0]).count == 1)
        #expect(second.selectedCandidate(for: second.pack.assets[1]) != nil)
        #expect(second.assetsToGenerate.map(\.name) == ["bolt", "star", "moon"])
    }

    @Test("image-playground-extender/18#AC2 an Asset whose prompt changed does not get its old images back")
    func changedPrompt() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        await session(sandbox, CappedGenerator(allowance: 5)).run()
        let reopened = session(sandbox, CappedGenerator(allowance: 0)) { $0 == "gear" ? "a cog wheel" : "a \($0)" }
        #expect(reopened.candidates(for: reopened.pack.assets[1]).isEmpty)
        #expect(reopened.assetsToGenerate.map(\.name) == ["gear"])
    }

    @Test("image-playground-extender/18#AC2 editing a prompt in the window drops that Asset's kept images")
    func editDropsKept() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let first = session(sandbox, CappedGenerator(allowance: 5))
        await first.run()
        first.update(pack: pack(five) { $0 == "home" ? "a cottage" : "a \($0)" })
        let reopened = session(sandbox, CappedGenerator(allowance: 0))
        #expect(reopened.candidates(for: reopened.pack.assets[0]).isEmpty)
        #expect(reopened.candidates(for: reopened.pack.assets[1]).count == 1)
    }
}

// MARK: - AC3 the run stops at the limit

@MainActor
@Suite("image-playground-extender/18 A run stops at the daily limit", .timeLimit(.minutes(1)))
struct LimitStopTests {
    @Test("image-playground-extender/18#AC3 the run stops at the first capped Asset; it and the rest stay pending; the Assets left are reported")
    func stopsAtLimit() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = CappedGenerator(allowance: 2)
        let run = session(sandbox, generator)
        var reported: [String]?
        run.onDailyLimit = { reported = $0 }
        await run.run()
        #expect(generator.prompts == ["a home", "a gear", "a bolt"]) // one try at the limit, then stop
        #expect(run.state(for: run.pack.assets[2]) == .pending)
        #expect(run.state(for: run.pack.assets[4]) == .pending)
        #expect(reported == ["bolt", "star", "moon"])
        #expect(run.message == "Apple's daily image limit was reached: 2 of 5 Assets done.")
    }

    @Test("image-playground-extender/18#AC1 two Assets in a row with no image in time count as the limit")
    func timeOutsCountAsLimit() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = CappedGenerator(allowance: 1, limitError: .timedOut("No image within 120s"))
        let run = session(sandbox, generator)
        var reported: [String]?
        run.onDailyLimit = { reported = $0 }
        await run.run()
        #expect(generator.prompts == ["a home", "a gear", "a bolt"])
        #expect(reported == ["gear", "bolt", "star", "moon"])
        #expect(run.state(for: run.pack.assets[1]) == .pending)
    }

    @Test("image-playground-extender/18#AC4 a run limited to some Assets makes only those that are still unchecked")
    func onlySome() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = CappedGenerator(allowance: 9)
        let run = session(sandbox, generator)
        run.setChecked(true, for: run.pack.assets[3])
        await run.run(autoAccept: true, only: ["star", "moon", "gone"])
        #expect(generator.prompts == ["a moon"])
    }
}

// MARK: - AC3, AC4, AC6 the saved queue and its retries

@MainActor
private final class Clock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(minutes: Double) { now += minutes * 60 }
}

@MainActor
@Suite("image-playground-extender/18 Resume queue", .timeLimit(.minutes(1)))
struct ResumeQueueTests {
    private func setUp(_ sandbox: Sandbox, allowance: Int) throws -> (PresetLibraryModel, ResumeController, CappedGenerator, Clock) {
        let generator = CappedGenerator(allowance: allowance)
        let store = PresetStore(folder: sandbox.presets)
        var draft = PackDraft.starter(name: "plush")
        draft.assets = five.map { AssetDraft(name: $0, prompt: "a \($0)") }
        try store.save(draft)
        let library = PresetLibraryModel(store: store, generator: generator, outputRoot: sandbox.output)
        let clock = Clock()
        let controller = ResumeController(library: library, queueFile: sandbox.url.appending(path: "queue.json"), now: { clock.now })
        return (library, controller, generator, clock)
    }

    @Test("image-playground-extender/18#AC3 a limit stop saves the queue with the next try; it is read back after a restart")
    func savesQueue() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (library, controller, _, clock) = try setUp(sandbox, allowance: 2)
        await library.session?.run()
        let queue = try #require(controller.queues.first)
        #expect(queue.assets == ["bolt", "star", "moon"])
        #expect(queue.presetName == "plush")
        #expect(queue.nextTry == clock.now.addingTimeInterval(2 * 3600))
        #expect(controller.summary(of: queue).hasPrefix("Daily limit reached: 2 of 5 done. Next try at "))

        let reread = ResumeController(library: library, queueFile: sandbox.url.appending(path: "queue.json"), now: { clock.now })
        #expect(reread.queues == controller.queues)
    }

    @Test("image-playground-extender/18#AC4 nothing happens before the next try; a try still at the limit costs one request and moves the next try on")
    func retryStillCapped() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (library, controller, generator, clock) = try setUp(sandbox, allowance: 2)
        await library.session?.run()
        clock.advance(minutes: 60)
        await controller.tick()
        #expect(generator.prompts.count == 3)
        clock.advance(minutes: 61)
        await controller.tick()
        #expect(generator.prompts.count == 4) // one request at the limit
        #expect(controller.queues.first?.nextTry == clock.now.addingTimeInterval(2 * 3600))
        #expect(controller.queues.first?.assets == ["bolt", "star", "moon"])
    }

    @Test("image-playground-extender/18#AC4 once the limit resets the try carries on through the queue, accepting images itself, and the queue empties")
    func retryWorks() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (library, controller, generator, clock) = try setUp(sandbox, allowance: 2)
        await library.session?.run()
        generator.refill(10)
        clock.advance(minutes: 121)
        await controller.tick()
        #expect(Array(generator.prompts.suffix(3)) == ["a bolt", "a star", "a moon"])
        #expect(controller.queues.isEmpty)
        #expect(library.session?.assetsToGenerate.isEmpty == true)
    }

    @Test("image-playground-extender/18#AC4 the retry interval can be changed and is kept")
    func interval() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (library, controller, _, clock) = try setUp(sandbox, allowance: 2)
        controller.retryMinutes = 30
        await library.session?.run()
        #expect(controller.queues.first?.nextTry == clock.now.addingTimeInterval(30 * 60))
        let reread = ResumeController(library: library, queueFile: sandbox.url.appending(path: "queue.json"), now: { clock.now })
        #expect(reread.retryMinutes == 30)
    }

    @Test("image-playground-extender/18#AC7 Pause stops the retries, Resume now runs at once, Clear forgets the queue")
    func controls() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (library, controller, generator, clock) = try setUp(sandbox, allowance: 2)
        await library.session?.run()
        let id = try #require(controller.queues.first?.presetID)
        controller.setPaused(true, presetID: id)
        clock.advance(minutes: 500)
        await controller.tick()
        #expect(generator.prompts.count == 3)
        await controller.resumeNow(presetID: id)
        #expect(generator.prompts.count == 4)
        controller.clear(presetID: id)
        #expect(controller.queues.isEmpty)
    }

    @Test("image-playground-extender/18#AC7 cancelling a resumed run keeps the Assets it did not make in the queue")
    func cancelKeepsQueue() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (library, controller, generator, clock) = try setUp(sandbox, allowance: 2)
        await library.session?.run()
        generator.refill(10)
        generator.onGenerate { await MainActor.run { library.session?.cancel() } }
        clock.advance(minutes: 121)
        await controller.tick()
        let queue = try #require(controller.queues.first, "the queue was cleared by a cancel")
        #expect(queue.assets.contains("star") && queue.assets.contains("moon"))
        let session = try #require(library.session)
        let queued = session.pack.assets.filter { queue.assets.contains($0.name) }
        #expect(queued.allSatisfy { !session.isChecked($0) })
    }

    @Test("image-playground-extender/18#AC6 a try that fell due while the Mac slept runs on wake")
    func wake() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (library, controller, generator, clock) = try setUp(sandbox, allowance: 2)
        await library.session?.run()
        generator.refill(10)
        clock.advance(minutes: 600) // asleep past the next try
        await controller.didWake()
        #expect(controller.queues.isEmpty)
    }

    @Test("image-playground-extender/18#AC5 the check run by the launch agent opens Extender only when a try is due")
    func dueCheck() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let (library, controller, _, clock) = try setUp(sandbox, allowance: 2)
        let file = sandbox.url.appending(path: "queue.json")
        #expect(!ResumeController.isTryDue(queueFile: file, now: clock.now))
        await library.session?.run()
        #expect(!ResumeController.isTryDue(queueFile: file, now: clock.now))
        #expect(ResumeController.isTryDue(queueFile: file, now: clock.now.addingTimeInterval(2 * 3600 + 1)))
        controller.setPaused(true, presetID: try #require(controller.queues.first?.presetID))
        #expect(!ResumeController.isTryDue(queueFile: file, now: clock.now.addingTimeInterval(9 * 3600)))
    }
}

// MARK: - AC5 the launch agent

@Suite("image-playground-extender/18 Launch agent")
struct ResumeAgentTests {
    @Test("image-playground-extender/18#AC5 turning the switch on writes a launch agent that checks at login and every 15 minutes, and loads it; off unloads and removes it")
    func installAndRemove() throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let calls = Mutex<[[String]]>([])
        let agent = ResumeAgent(
            folder: sandbox.url.appending(path: "LaunchAgents", directoryHint: .isDirectory),
            executable: URL(filePath: "/Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender"),
            launchctl: { arguments in calls.withLock { $0.append(arguments) } }
        )
        #expect(!agent.isInstalled)
        try agent.install()
        #expect(agent.isInstalled)
        let plist = try #require(NSDictionary(contentsOf: agent.plistFile) as? [String: Any])
        #expect(plist["Label"] as? String == "local.ImagePlaygroundExtender.resume")
        #expect(plist["ProgramArguments"] as? [String] == ["/Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender", "--resume-check"])
        #expect(plist["RunAtLoad"] as? Bool == true)
        #expect(plist["StartInterval"] as? Int == 900)
        #expect(calls.withLock { $0 }.last?.first == "bootstrap")

        try agent.uninstall()
        #expect(!agent.isInstalled)
        #expect(calls.withLock { $0 }.last?.first == "bootout")
    }
}

// MARK: - AC7 over MCP

@MainActor
@Suite("image-playground-extender/18 Resume queue over MCP", .timeLimit(.minutes(1)))
struct ResumeQueueAgentTests {
    @Test("image-playground-extender/18#AC7 get_run_status reports the queue; resume_queue tries it now")
    func statusAndResume() async throws {
        let sandbox = try Sandbox(); defer { sandbox.remove() }
        let generator = CappedGenerator(allowance: 2)
        let library = PresetLibraryModel(store: PresetStore(folder: sandbox.presets), generator: generator, outputRoot: sandbox.output)
        let controller = ResumeController(library: library, queueFile: sandbox.url.appending(path: "queue.json"))
        let handler = ControlHandler(library: library, candidateFolder: sandbox.url.appending(path: "c"), resume: controller)
        let pack: JSONValue = .object([
            "name": .string("plush"), "stylePrompt": .string("plush icon"), "sizes": .array([.number(64)]),
            "assets": .array(five.map { .object(["name": .string($0), "prompt": .string("a \($0)")]) }),
        ])
        _ = await handler.handle(tool: "create_preset", arguments: .object(["pack": pack]))
        _ = await handler.handle(tool: "generate", arguments: .object(["autoAccept": .bool(true)]))
        let status = try #require(await handler.handle(tool: "get_run_status", arguments: .object(["waitSeconds": .number(5)])).value)
        let queue = try #require(status["resumeQueue"]?.arrayValue?.first)
        #expect(queue["assetsLeft"] == .array([.string("bolt"), .string("star"), .string("moon")]))
        #expect(queue["summary"]?.stringValue?.hasPrefix("Daily limit reached: 2 of 5 done.") == true)
        #expect(status["retryMinutes"] == .number(120))

        generator.refill(10)
        let resumed = try #require(await handler.handle(tool: "resume_queue", arguments: .object([:])).value)
        #expect(resumed["assets"] == .array([.string("bolt"), .string("star"), .string("moon")]))
        let after = try #require(await handler.handle(tool: "get_run_status", arguments: .object(["waitSeconds": .number(5)])).value)
        #expect(after["resumeQueue"] == .array([]))
        if case .ok = await handler.handle(tool: "resume_queue", arguments: .object([:])) { Issue.record("no queue: resume_queue should be refused") }
    }

    @Test("image-playground-extender/18#AC7 the tool is listed and the queue is documented")
    func docs() throws {
        #expect(ControlTools.all.map(\.name).contains("resume_queue"))
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let agents = try String(contentsOf: root.appending(path: "docs/agents.md"), encoding: .utf8)
        #expect(agents.contains("resume_queue") && agents.contains("resumeQueue"))
        let guide = try String(contentsOf: root.appending(path: "docs/user-guide.md"), encoding: .utf8)
        #expect(guide.contains("daily limit") && guide.contains("Resume when Extender is closed"))
    }
}
