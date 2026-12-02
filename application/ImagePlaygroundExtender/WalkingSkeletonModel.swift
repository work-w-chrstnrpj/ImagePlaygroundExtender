import Foundation
import Observation

/// Ticket 02 walking skeleton: one hard-coded prompt through any `ImageGenerating`, saved as one PNG.
@MainActor
@Observable
final class WalkingSkeletonModel {
    enum State: Equatable {
        case idle
        case generating
        case saved(URL, width: Int, height: Int)
        case failed(ImageGenerationError)
    }

    static let defaultOutputURL = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent("Pictures/ImagePlaygroundExtender/walking-skeleton.png")

    static let request = GenerationRequest(
        prompts: ["a neon cyberpunk cat icon"], style: .illustration, count: 1
    )

    private(set) var state: State = .idle
    private let generator: any ImageGenerating
    private let outputURL: URL

    init(generator: any ImageGenerating, outputURL: URL = WalkingSkeletonModel.defaultOutputURL) {
        self.generator = generator
        self.outputURL = outputURL
    }

    func generate() async {
        state = .generating
        do {
            guard let image = try await generator.generate(Self.request).first else {
                state = .failed(.failed("The model returned no image."))
                return
            }
            do {
                try PNGWriter.write(image, to: outputURL)
            } catch {
                state = .failed(.failed(error.localizedDescription))
                return
            }
            state = .saved(outputURL, width: image.width, height: image.height)
        } catch {
            state = .failed(error)
        }
    }
}
