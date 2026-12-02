import Foundation
import Observation

/// State behind the Pack screen: the loaded Pack and its run session, or the error text from the last load.
@MainActor
@Observable
final class PackDocumentModel {
    private(set) var pack: Pack?
    private(set) var errorMessage: String?
    /// The run for the loaded Pack; nil when no Pack is loaded.
    private(set) var session: PackSession?

    private let generator: any ImageGenerating

    init(generator: any ImageGenerating = ImageCreatorGenerator()) {
        self.generator = generator
    }

    /// Loads the Pack file at `url`, replacing whatever was loaded before (and cancelling its run).
    func load(url: URL) {
        session?.cancel()
        do {
            let loaded = try PackLoader.load(from: url)
            pack = loaded
            session = PackSession(pack: loaded, generator: generator)
            errorMessage = nil
        } catch {
            pack = nil
            session = nil
            errorMessage = error.message
        }
    }
}
