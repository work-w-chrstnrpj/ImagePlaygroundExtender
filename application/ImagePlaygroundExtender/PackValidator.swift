import Foundation

/// The Pack rules from docs/pack-format.md, applied to a `PackDraft`. Used both for a loaded file (`PackLoader`)
/// and for live edits in the window, so both give the same `PackError` messages. Stops at the first problem.
enum PackValidator {

    static func validate(_ draft: PackDraft) throws(PackError) -> Pack {
        let stylePrompt = try requiredText(draft.stylePrompt, field: "stylePrompt")
        let sizes = try validSizes(draft.sizes, field: "sizes")

        guard !draft.assets.isEmpty else { throw .noAssets }
        var assets: [Asset] = []
        var seenNames: Set<String> = []
        for (index, assetDraft) in draft.assets.enumerated() {
            let field = "assets[\(index)]"
            let name = try safeName(requiredText(assetDraft.name, field: "\(field).name"), field: "\(field).name")
            let prompt = try requiredText(assetDraft.prompt, field: "\(field).prompt")
            let sizeOverride = try assetDraft.sizes.map { sizes throws(PackError) in
                try validSizes(sizes, field: "\(field).sizes")
            }
            // The default macOS file system ignores case, so "Home" and "home" would overwrite each other.
            guard seenNames.insert(name.lowercased()).inserted else { throw .duplicateAssetName(name) }
            assets.append(Asset(name: name, prompt: prompt, sizeOverride: sizeOverride))
        }

        let name = try safeName(requiredText(draft.name, field: "name"), field: "name")

        return Pack(
            name: name,
            stylePrompt: stylePrompt,
            referenceImageURL: try referenceImageURL(draft.referenceImagePath),
            sizes: sizes,
            removeBackground: draft.removeBackground,
            assets: assets,
            id: draft.id
        )
    }

    /// Reads sizes typed as text, such as `64, 128`. Blank pieces are skipped. A piece that is not a whole number
    /// gives the same error as a non-integer in a file, for example `sizes[1] must be a positive integer`.
    static func parseSizes(_ text: String, field: String) throws(PackError) -> [Int] {
        let pieces = text.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init)
        var sizes: [Int] = []
        for (index, piece) in pieces.enumerated() {
            if let whole = Int(piece) {
                sizes.append(whole)
            } else if let number = Double(piece), number.rounded() == number, let whole = Int(exactly: number) {
                sizes.append(whole)
            } else {
                throw .wrongType(field: "\(field)[\(index)]", expected: "a positive integer")
            }
        }
        return sizes
    }

    private static func requiredText(_ value: String, field: String) throws(PackError) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .missingOrEmpty(field: field) }
        return trimmed
    }

    private static func validSizes(_ sizes: [Int], field: String) throws(PackError) -> [Int] {
        guard !sizes.isEmpty else { throw .missingOrEmpty(field: field) }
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

    /// The draft holds an absolute path (`PackLoader` resolves relative ones against the file's folder;
    /// `~` is expanded here too). Blank means none. It must exist and be a file.
    private static func referenceImageURL(_ path: String) throws(PackError) -> URL? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let url = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw .referenceImageNotFound(path: url.path)
        }
        return url
    }
}
