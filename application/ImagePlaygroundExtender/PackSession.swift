import CoreGraphics
import Foundation
import Observation

/// One generated image offered for an Asset. Identity is the `id`, so a pick can refer to it.
struct Candidate: Identifiable, Equatable, Sendable {
    let id: UUID
    /// The image as the model returned it.
    let image: CGImage

    init(id: UUID = UUID(), image: CGImage) {
        self.id = id
        self.image = image
    }

    static func == (lhs: Candidate, rhs: Candidate) -> Bool { lhs.id == rhs.id }
}

/// Where one Asset is in a run.
enum AssetRunState: Equatable {
    /// Not started yet (also after the run stopped because the model is unavailable).
    case pending
    case generating
    case done([Candidate])
    /// This Asset's generation failed; the message is shown in place of its grid.
    case failed(String)
    /// The run was cancelled before this Asset produced Candidates.
    case cancelled

    var candidates: [Candidate] {
        if case .done(let candidates) = self { candidates } else { [] }
    }
}

/// Runs a Pack: generates Candidates for every Asset through any `ImageGenerating`.
/// The "Pack session" test seam from the spec; ticket 05 adds picking and export here.
@MainActor
@Observable
final class PackSession {
    static let candidatesPerAsset = 4

    let pack: Pack
    /// Run-level message, for example when the model is unavailable. Nil when there is nothing to say.
    private(set) var message: String?
    private(set) var isRunning = false
    private var states: [Asset.ID: AssetRunState] = [:]

    private let generator: any ImageGenerating
    private var runTask: Task<Void, Never>?

    init(pack: Pack, generator: any ImageGenerating) {
        self.pack = pack
        self.generator = generator
    }

    func state(for asset: Asset) -> AssetRunState {
        states[asset.id] ?? .pending
    }

    func candidates(for asset: Asset) -> [Candidate] {
        state(for: asset).candidates
    }

    /// The request for one Asset: text concepts are the Style prompt then the Asset prompt,
    /// low variety, personalization off, and the Pack's reference image when it has one.
    static func request(for asset: Asset, in pack: Pack) -> GenerationRequest {
        GenerationRequest(
            prompts: [pack.stylePrompt, asset.prompt],
            style: .illustration,
            count: candidatesPerAsset,
            variety: .low,
            personalization: .disabled,
            referenceImageURL: pack.referenceImageURL
        )
    }

    /// Starts a run without waiting for it (for buttons).
    func start() {
        guard !isRunning else { return }
        Task { await run() }
    }

    /// Generates Candidates for every Asset in order and returns when the run ends.
    /// Does nothing if a run is already going.
    func run() async {
        guard !isRunning else { return }
        isRunning = true
        message = nil
        let task = Task { await generateAll() }
        runTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        runTask = nil
        isRunning = false
    }

    /// Stops further generation. Candidates already produced are kept; Assets not finished become `.cancelled`.
    func cancel() {
        runTask?.cancel()
    }

    private func generateAll() async {
        do throws(ImageGenerationError) {
            try await generator.checkAvailability()
        } catch {
            message = error.localizedDescription
            return
        }
        // Clear earlier results only once the model is known to be usable, so an unavailable re-run keeps them.
        states = [:]
        for asset in pack.assets {
            if Task.isCancelled {
                states[asset.id] = .cancelled
                continue
            }
            states[asset.id] = .generating
            do throws(ImageGenerationError) {
                let images = try await generator.generate(Self.request(for: asset, in: pack))
                states[asset.id] = images.isEmpty
                    ? .failed("The model returned no images.")
                    : .done(images.map { Candidate(image: $0) })
            } catch .unavailable where Task.isCancelled {
                states[asset.id] = .cancelled
            } catch .unavailable {
                // The model went away: stop with one message instead of failing every Asset.
                states[asset.id] = .pending
                message = ImageGenerationError.unavailable.localizedDescription
                return
            } catch .cancelled {
                states[asset.id] = .cancelled
            } catch {
                states[asset.id] = Task.isCancelled ? .cancelled : .failed(error.localizedDescription)
            }
        }
    }
}
