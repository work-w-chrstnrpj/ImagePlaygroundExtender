import Foundation
import Observation

/// State behind the Pack screen: the loaded Pack, or the error text from the last load.
@MainActor
@Observable
final class PackDocumentModel {
    private(set) var pack: Pack?
    private(set) var errorMessage: String?

    /// Loads the Pack file at `url`, replacing whatever was loaded before.
    func load(url: URL) {
        do {
            pack = try PackLoader.load(from: url)
            errorMessage = nil
        } catch {
            pack = nil
            errorMessage = error.message
        }
    }
}
