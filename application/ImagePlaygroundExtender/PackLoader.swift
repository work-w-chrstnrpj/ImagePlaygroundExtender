import Foundation

/// Reads a Pack JSON file and returns a validated `Pack`, or a `PackError` naming what is wrong.
/// The file format is documented in docs/pack-format.md.
enum PackLoader {

    static func load(from url: URL) throws(PackError) -> Pack {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw .unreadable(path: url.path)
        }

        let file: PackFile
        do {
            file = try JSONDecoder().decode(PackFile.self, from: data)
        } catch let error as DecodingError {
            throw packError(from: error)
        } catch {
            throw .notJSON
        }

        return try validate(file, from: url)
    }

    // MARK: - Validation

    private static func validate(_ file: PackFile, from url: URL) throws(PackError) -> Pack {
        let stylePrompt = try requiredText(file.stylePrompt, field: "stylePrompt")
        let sizes = try validSizes(file.sizes, field: "sizes")

        guard let assetFiles = file.assets, !assetFiles.isEmpty else { throw .noAssets }
        var assets: [Asset] = []
        var seenNames: Set<String> = []
        for (index, assetFile) in assetFiles.enumerated() {
            let field = "assets[\(index)]"
            let name = try safeName(requiredText(assetFile.name, field: "\(field).name"), field: "\(field).name")
            let prompt = try requiredText(assetFile.prompt, field: "\(field).prompt")
            let sizeOverride = try assetFile.sizes.map { sizes throws(PackError) in
                try validSizes(sizes, field: "\(field).sizes")
            }
            // The default macOS file system ignores case, so "Home" and "home" would overwrite each other.
            guard seenNames.insert(name.lowercased()).inserted else { throw .duplicateAssetName(name) }
            assets.append(Asset(name: name, prompt: prompt, sizeOverride: sizeOverride))
        }

        let trimmedName = file.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = try safeName(trimmedName.isEmpty ? url.deletingPathExtension().lastPathComponent : trimmedName, field: "name")

        return Pack(
            name: name,
            stylePrompt: stylePrompt,
            referenceImageURL: try referenceImageURL(file.referenceImage, relativeTo: url.deletingLastPathComponent()),
            sizes: sizes,
            removeBackground: file.removeBackground ?? false,
            assets: assets,
            sourceURL: url
        )
    }

    private static func requiredText(_ value: String?, field: String) throws(PackError) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { throw .missingOrEmpty(field: field) }
        return trimmed
    }

    private static func validSizes(_ numbers: [WholeNumber]?, field: String) throws(PackError) -> [Int] {
        guard let sizes = numbers?.map(\.value), !sizes.isEmpty else { throw .missingOrEmpty(field: field) }
        if let bad = sizes.first(where: { $0 <= 0 }) { throw .nonPositiveSize(field: field, value: bad) }
        return sizes
    }

    /// Names become file and folder names in the export, so reject anything that would escape or hide them.
    private static func safeName(_ name: String, field: String) throws(PackError) -> String {
        let forbidden = CharacterSet(charactersIn: "/:").union(.controlCharacters)
        guard !name.hasPrefix("."), name.rangeOfCharacter(from: forbidden) == nil else {
            throw .unsafeName(field: field, value: name)
        }
        return name
    }

    /// Resolves the path against the Pack file's folder (absolute and `~` paths are used as is). Blank means none.
    private static func referenceImageURL(_ path: String?, relativeTo folder: URL) throws(PackError) -> URL? {
        let trimmed = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = (expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : folder.appendingPathComponent(expanded)
        ).standardizedFileURL

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw .referenceImageNotFound(path: url.path)
        }
        return url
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
        default: return "text"
        }
    }
}

/// The Pack file as written on disk: every field optional so validation can name what is missing.
private struct PackFile: Decodable {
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
