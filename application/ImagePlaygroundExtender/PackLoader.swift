import Foundation

/// Reads a Pack JSON file and returns a validated `Pack`, or a `PackError` naming what is wrong.
/// Reading turns the file into a `PackDraft`; `PackValidator` then applies the same rules the editor uses.
/// The file format is documented in docs/pack-format.md.
enum PackLoader {

    static func load(from url: URL) throws(PackError) -> Pack {
        try PackValidator.validate(draft(from: url))
    }

    /// Reads the file into a draft without validating it. A blank `name` becomes the file name without `.json`
    /// when `nameFromFile` is true; a missing `id` becomes a new one; a relative reference image path is resolved
    /// against the file's folder, so the draft holds an absolute path. Only unreadable files and wrong JSON
    /// types throw here.
    static func draft(from url: URL, nameFromFile: Bool = true) throws(PackError) -> PackDraft {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw .unreadable(path: url.path)
        }
        return try draft(
            from: data,
            fallbackName: nameFromFile ? url.deletingPathExtension().lastPathComponent : "",
            folder: url.deletingLastPathComponent()
        )
    }

    /// Reads Pack JSON data into a draft without validating it (for example a Pack sent by an agent, ticket 10).
    /// A blank `name` becomes `fallbackName`; a relative reference image path resolves against `folder`.
    static func draft(from data: Data, fallbackName: String, folder: URL) throws(PackError) -> PackDraft {
        let file: PackFile
        do {
            file = try JSONDecoder().decode(PackFile.self, from: data)
        } catch let error as DecodingError {
            throw packError(from: error)
        } catch {
            throw .notJSON
        }

        let trimmedName = file.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return PackDraft(
            id: file.id ?? UUID(),
            name: trimmedName.isEmpty ? fallbackName : trimmedName,
            stylePrompt: file.stylePrompt ?? "",
            referenceImagePath: absolutePath(file.referenceImage, relativeTo: folder),
            sizes: file.sizes?.map(\.value) ?? [],
            removeBackground: file.removeBackground ?? false,
            assets: (file.assets ?? []).map { asset in
                AssetDraft(name: asset.name ?? "", prompt: asset.prompt ?? "", sizes: asset.sizes?.map(\.value))
            }
        )
    }

    /// Resolves the path against the Pack file's folder (absolute and `~` paths are used as is). Blank stays blank.
    private static func absolutePath(_ path: String?, relativeTo folder: URL) -> String {
        let trimmed = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return "" }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return (expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : folder.appendingPathComponent(expanded)
        ).standardizedFileURL.path
    }

    // MARK: - Decoding errors

    /// Turns a DecodingError into a message naming the field, e.g. `assets[0].sizes[1] must be a positive integer`.
    private static func packError(from error: DecodingError) -> PackError {
        let path: [any CodingKey]
        switch error {
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            path = context.codingPath
        case .dataCorrupted(let context):
            // An empty path means the bytes themselves are not JSON; otherwise a value did not fit (e.g. 12.5 as a size).
            if context.codingPath.isEmpty { return .notJSON }
            path = context.codingPath
        case .keyNotFound(let key, let context):
            path = context.codingPath + [key]
        @unknown default:
            return .notJSON
        }
        return .wrongType(field: fieldName(path), expected: expectedType(path))
    }

    private static func fieldName(_ path: [any CodingKey]) -> String {
        guard !path.isEmpty else { return "The Pack file" }
        var name = ""
        for key in path {
            if let index = key.intValue {
                name += "[\(index)]"
            } else {
                name += name.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        return name
    }

    private static func expectedType(_ path: [any CodingKey]) -> String {
        guard let last = path.last else { return "a JSON object" }
        if last.intValue != nil {
            let parent = path.dropLast().last?.stringValue
            return parent == "assets" ? "an object with name and prompt" : "a positive integer"
        }
        switch last.stringValue {
        case "sizes": return "a list of positive integers"
        case "assets": return "a list of Assets"
        case "removeBackground": return "true or false"
        case "id": return "a UUID string"
        default: return "text"
        }
    }
}

/// The Pack file as written on disk: every field optional so validation can name what is missing.
private struct PackFile: Decodable {
    let id: UUID?
    let name: String?
    let stylePrompt: String?
    let referenceImage: String?
    let sizes: [WholeNumber]?
    let removeBackground: Bool?
    let assets: [AssetFile]?

    struct AssetFile: Decodable {
        let name: String?
        let prompt: String?
        let sizes: [WholeNumber]?
    }
}

/// An integer in the JSON. Decoding `Int` directly reports `12.5` as corrupt data with no field path,
/// so read a number and check it is whole, keeping the path for the error message.
private struct WholeNumber: Decodable {
    let value: Int

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let number = try container.decode(Double.self)
        guard number.rounded() == number, let whole = Int(exactly: number) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\(number) is not a whole number")
        }
        value = whole
    }
}
