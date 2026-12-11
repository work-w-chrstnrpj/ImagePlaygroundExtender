import CoreGraphics
import Foundation

/// The one seam for image generation (ADR-0001). App code and tests depend only on this;
/// the real model lives behind `ImageCreatorGenerator`.
protocol ImageGenerating: Sendable {
    /// Returns when the model can be used; throws `.unavailable` (or another error) when it cannot.
    /// Called once before a run so an unavailable model gives a message instead of a run.
    func checkAvailability() async throws(ImageGenerationError)

    /// Generates up to `request.count` images. Throws only `ImageGenerationError`.
    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage]
}

/// What to generate. App-owned types, so nothing outside the adapter needs `ImagePlayground`.
struct GenerationRequest: Sendable, Equatable {
    /// Text concepts, for example the Style prompt and the Asset prompt.
    var prompts: [String]
    var style: GenerationStyle = .illustration
    /// How many images to ask for (the model's `limit`).
    var count: Int = 1
    var variety: CreationVariety = .automatic
    var personalization: Personalization = .automatic
    /// Optional reference image file, used as an image concept.
    var referenceImageURL: URL? = nil
    /// Accept the first image the Image Playground window shows, with no click (ADR-0004). Ignored by the batch model.
    var autoAccept: Bool = false
}

enum GenerationStyle: String, Sendable, CaseIterable {
    case animation, illustration, sketch
}

enum CreationVariety: Sendable {
    case automatic, low, high
}

enum Personalization: Sendable {
    case automatic, enabled, disabled
}

enum ImageGenerationError: Error, Equatable {
    /// Apple Intelligence or the image model is not available on this Mac.
    case unavailable
    /// The model refused because the app is not in the foreground.
    case backgroundForbidden
    case cancelled
    case failed(String)
    /// Apple's daily Image Playground limit was reached (its window said so); try again later (ticket 18).
    case dailyLimit
    /// No image arrived within the Auto-accept time limit; the reason says how long was waited.
    case timedOut(String)
}

extension ImageGenerationError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .unavailable:
            "Image generation is unavailable. Check that Apple Intelligence is turned on and its models have finished downloading."
        case .backgroundForbidden:
            "Image generation was refused because the app is not in the foreground."
        case .cancelled:
            "Image generation was cancelled."
        case .failed(let reason), .timedOut(let reason):
            "Image generation failed: \(reason)"
        case .dailyLimit:
            "Apple's daily Image Playground limit was reached. Extender can try again later."
        }
    }
}
