import CoreGraphics
import Foundation
import ImageIO
import Observation

/// Bridges an async generation request to Apple's Image Playground window (ADR-0002).
/// `WindowImageGenerator` asks for an image; the root view shows the window while `current` is set and reports
/// back with `complete`, `cancel` or `dismissed`. One window at a time. No `ImagePlayground` import, so it is unit tested.
@MainActor
@Observable
final class ImagePlaygroundPresenter {
    struct Request: Identifiable, Equatable {
        let id: UUID
        let generation: GenerationRequest
    }

    /// What pressing the window's Done button did (ADR-0004).
    enum AcceptResult: Equatable, Sendable {
        case pressed
        /// Done is there but disabled: no image is ready yet.
        case notReady
        /// Done could not be found (for example Apple changed the window).
        case notFound
        case noWindow
    }

    /// The window to show; nil when none is open.
    private(set) var current: Request?
    /// Why an Auto-accept window is waiting for the owner, if it is; nil otherwise.
    private(set) var note: String?
    /// Presses Done in the open window; set by the window host. Nil when no window can be pressed.
    var acceptHandler: (@MainActor () -> AcceptResult)?
    /// With Auto-accept, an Asset with no image after this long fails ("No image within …").
    var autoAcceptTimeout: Duration = .seconds(120)
    /// With Auto-accept, how long Done may be missing before the Asset is left to the owner.
    var doneSearchGrace: Duration = .seconds(15)
    var pollInterval: Duration = .milliseconds(500)
    private var continuation: CheckedContinuation<Result<URL, ImageGenerationError>, Never>?
    private var autoAcceptTask: Task<Void, Never>?

    /// Shows the window for `generation` and returns the file of the image the owner accepted.
    /// Throws `.cancelled` when the owner closes the window or the calling task is cancelled.
    func image(for generation: GenerationRequest) async throws(ImageGenerationError) -> URL {
        if Task.isCancelled { throw .cancelled }
        // Only one window at a time: an earlier request still waiting is cancelled.
        finish(.failure(.cancelled))
        let request = Request(id: UUID(), generation: generation)
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                self.current = request
                if generation.autoAccept {
                    self.autoAcceptTask = Task { [weak self] in await self?.autoAccept(request.id) }
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(request.id) }
        }
        return try result.get()
    }

    /// The owner accepted an image in the window with id `id`.
    func complete(_ id: UUID, url: URL) {
        guard current?.id == id else { return }
        finish(.success(url))
    }

    /// The owner cancelled the window with id `id` (or the run was cancelled).
    func cancel(_ id: UUID) {
        guard current?.id == id else { return }
        finish(.failure(.cancelled))
    }

    /// Presses Done in the open window (the `accept_image` tool).
    func accept() -> AcceptResult {
        guard current != nil else { return .noWindow }
        return acceptHandler?() ?? .notFound
    }

    /// Closes the open window without an image (the `skip_asset` tool); false when none is open.
    @discardableResult
    func skip() -> Bool {
        guard let current else { return false }
        cancel(current.id)
        return true
    }

    /// Auto-accept: presses Done as soon as it is enabled; fails the Asset with `.timedOut` after `autoAcceptTimeout`
    /// (two in a row count as Apple's daily limit, ticket 18). If Done is not found within `doneSearchGrace`, a `note`
    /// asks the owner to click it, Extender keeps looking for it, and the time limit still applies, so an unattended run
    /// never waits forever (ticket 21). Apple's limit message is drawn in its out-of-process view and is not readable
    /// from here (ticket 18 probe), so the time-out is how the limit shows.
    private func autoAccept(_ id: UUID) async {
        let clock = ContinuousClock()
        let start = clock.now
        var pressed = false
        var doneMissing = false
        while current?.id == id, !Task.isCancelled {
            if !pressed {
                switch accept() {
                case .pressed:
                    pressed = true
                    note = nil
                case .notFound where clock.now - start >= doneSearchGrace:
                    if !doneMissing {
                        doneMissing = true
                        note = "Waiting for the owner: Extender could not find Image Playground's Done button, so it cannot accept the image itself. Click Done, or the Asset fails when the time limit ends."
                    }
                default:
                    break
                }
            }
            if clock.now - start >= autoAcceptTimeout {
                let seconds = Double(autoAcceptTimeout.components.seconds) + Double(autoAcceptTimeout.components.attoseconds) / 1e18
                let reason = "No image within \(seconds.formatted(.number.precision(.fractionLength(0...1))))s"
                finish(.failure(.timedOut(doneMissing && !pressed ? reason + " (Image Playground's Done button was not found)" : reason)))
                return
            }
            do { try await Task.sleep(for: pollInterval) } catch { return }
        }
    }

    /// The window with id `id` closed. If it closed without an image, that is a cancel.
    func dismissed(_ id: UUID) {
        cancel(id)
    }

    private func finish(_ result: Result<URL, ImageGenerationError>) {
        let continuation = self.continuation
        self.continuation = nil
        autoAcceptTask?.cancel()
        autoAcceptTask = nil
        note = nil
        current = nil
        continuation?.resume(returning: result)
    }
}

/// `ImageGenerating` through the Image Playground window: one image per window, whatever `request.count` asks for.
struct WindowImageGenerator: ImageGenerating {
    let presenter: ImagePlaygroundPresenter
    /// Whether the window can be shown on this Mac (`ImagePlaygroundViewController.isAvailable` in the app).
    let isAvailable: @Sendable () async -> Bool
    /// Pause before opening a window, so the previous one has finished closing and SwiftUI presents the next.
    var settleDelay: Duration = .milliseconds(400)

    func checkAvailability() async throws(ImageGenerationError) {
        guard await isAvailable() else { throw .unavailable }
    }

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        if settleDelay > .zero {
            do { try await Task.sleep(for: settleDelay) } catch { throw .cancelled }
        }
        let url = try await presenter.image(for: request)
        return [try Self.loadImage(at: url)]
    }

    /// Reads the window's image file; the file is temporary, so it is read at once.
    static func loadImage(at url: URL) throws(ImageGenerationError) -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw .failed("The image from Image Playground could not be read: \(url.path)")
        }
        return image
    }
}

/// Uses `primary` (the silent batch model) and, when it reports `.unavailable`, `fallback` (the window). ADR-0002.
struct FallbackGenerator: ImageGenerating {
    let primary: any ImageGenerating
    let fallback: any ImageGenerating

    func checkAvailability() async throws(ImageGenerationError) {
        do throws(ImageGenerationError) {
            try await primary.checkAvailability()
        } catch .unavailable {
            try await fallback.checkAvailability()
        }
    }

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        do throws(ImageGenerationError) {
            return try await primary.generate(request)
        } catch .unavailable where !Task.isCancelled {
            return try await fallback.generate(request)
        }
    }
}
