import Foundation

/// Why a Pack file could not be loaded. Every case names the field at fault, so `message` can be shown to the owner as is.
/// Field paths look like `stylePrompt`, `sizes[0]`, `assets[2].sizes`.
enum PackError: Error, Equatable, LocalizedError {
    case unreadable(path: String)
    case notJSON
    case wrongType(field: String, expected: String)
    case missingOrEmpty(field: String)
    case noAssets
    case duplicateAssetName(String)
    case unsafeName(field: String, value: String)
    case nonPositiveSize(field: String, value: Int)
    case referenceImageNotFound(path: String)

    var message: String {
        switch self {
        case .unreadable(let path):
            "The Pack file could not be read: \(path)"
        case .notJSON:
            "The Pack file is not valid JSON"
        case .wrongType(let field, let expected):
            "\(field) must be \(expected)"
        case .missingOrEmpty(let field):
            "\(field) is missing or empty"
        case .noAssets:
            "assets is missing or empty; a Pack needs at least one Asset"
        case .duplicateAssetName(let name):
            "Asset name '\(name)' is used more than once"
        case .unsafeName(let field, let value):
            "\(field) '\(value)' cannot be used as a file name; avoid '/', ':', control characters and a leading '.'"
        case .nonPositiveSize(let field, let value):
            "\(field) contains \(value); sizes must be positive integers"
        case .referenceImageNotFound(let path):
            "referenceImage not found: \(path)"
        }
    }

    var errorDescription: String? { message }
}
