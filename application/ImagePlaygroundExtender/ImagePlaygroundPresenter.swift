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

    /// The window to show; nil when none is open.
    private(set) var current: Request?
    private var continuation: CheckedContinuation<Result<URL, ImageGenerationError>, Never>?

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

    /// The window with id `id` closed. If it closed without an image, that is a cancel.
    func dismissed(_ id: UUID) {
        cancel(id)
    }

    private func finish(_ result: Result<URL, ImageGenerationError>) {
        let continuation = self.continuation
        self.continuation = nil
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
