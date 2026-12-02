import CoreGraphics
import Foundation
import ImagePlayground

/// The real `ImageGenerating` adapter on Apple's on-device `ImageCreator`.
/// The only file that imports `ImagePlayground`, so the 27.0 deprecation stays here (ADR-0001).
struct ImageCreatorGenerator: ImageGenerating {

    /// Constructing `ImageCreator` is the availability check: it throws `notSupported`/`unavailable` otherwise.
    func checkAvailability() async throws(ImageGenerationError) {
        do {
            _ = try await ImageCreator()
        } catch {
            throw Self.map(error)
        }
    }

    func generate(_ request: GenerationRequest) async throws(ImageGenerationError) -> [CGImage] {
        do {
            let creator = try await ImageCreator()
            let sequence = creator.images(
                for: try Self.concepts(for: request),
                style: Self.style(request.style),
                options: Self.options(for: request),
                limit: request.count
            )
            var images: [CGImage] = []
            for try await created in sequence {
                images.append(created.cgImage)
            }
            return images
        } catch {
            throw Self.map(error)
        }
    }

    /// Style identifiers the model offers on this Mac. Empty if the model is unavailable.
    static func availableStyleIDs() async -> [String] {
        (try? await ImageCreator())?.availableStyles.map(\.id) ?? []
    }

    /// Maps any error from `ImageCreator` to the app's error type.
    static func map(_ error: any Error) -> ImageGenerationError {
        if let error = error as? ImageGenerationError { return error }
        if error is CancellationError { return .cancelled }
        guard let error = error as? ImageCreator.Error else {
            return .failed(error.localizedDescription)
        }
        switch error {
        case .notSupported, .unavailable:
            return .unavailable
        case .backgroundCreationForbidden:
            return .backgroundForbidden
        case .creationCancelled:
            return .cancelled
        default:
            return .failed("\(error) (\(error.localizedDescription))")
        }
    }

    /// Text concepts for the prompts, then one image concept when the request has a reference image (ticket 07).
    static func concepts(for request: GenerationRequest) throws(ImageGenerationError) -> [ImagePlaygroundConcept] {
        var concepts = request.prompts.map { ImagePlaygroundConcept.text($0) }
        if let url = request.referenceImageURL {
            guard let concept = ImagePlaygroundConcept.image(url) else {
                throw .failed("The reference image could not be read: \(url.path)")
            }
            concepts.append(concept)
        }
        return concepts
    }

    private static func style(_ style: GenerationStyle) -> ImagePlaygroundStyle {
        switch style {
        case .animation: .animation
        case .illustration: .illustration
        case .sketch: .sketch
        }
    }

    private static func options(for request: GenerationRequest) -> ImagePlaygroundOptions {
        var options = ImagePlaygroundOptions()
        options.creationVariety = switch request.variety {
        case .automatic: .automatic
        case .low: .low
        case .high: .high
        }
        options.personalization = switch request.personalization {
        case .automatic: .automatic
        case .enabled: .enabled
        case .disabled: .disabled
        }
        return options
    }
}
