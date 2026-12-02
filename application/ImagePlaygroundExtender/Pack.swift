import Foundation

/// A validated Pack: one Style prompt, optional reference image, target sizes and a list of Assets.
/// Built by `PackValidator` (from a file through `PackLoader`, or from the editor's draft), so every value here
/// has passed validation (see docs/pack-format.md).
struct Pack: Sendable, Equatable {
    /// Pack name, also the output folder name. Safe to use as a file name.
    let name: String
    /// Shared text applied to every Asset. Trimmed, never empty.
    let stylePrompt: String
    /// Absolute URL of an existing reference image file, or nil when the Pack has none.
    let referenceImageURL: URL?
    /// Square target sizes in pixels, all positive, never empty.
    let sizes: [Int]
    /// Whether exports remove the background.
    let removeBackground: Bool
    /// At least one Asset; names are unique ignoring case.
    let assets: [Asset]
    /// Stable identity from the Pack's `id` (a Preset keeps it across renames). Owns the export folder.
    let id: UUID

    /// The sizes to export for `asset`: its own override if it has one, otherwise the Pack sizes.
    func targetSizes(for asset: Asset) -> [Int] {
        asset.sizeOverride ?? sizes
    }
}

/// One item in a Pack; it becomes one PNG per target size.
struct Asset: Sendable, Equatable, Identifiable {
    /// Unique within the Pack, safe to use as a file name.
    let name: String
    /// The Asset's own prompt, combined with the Pack's Style prompt at generation time. Trimmed, never empty.
    let prompt: String
    /// Square sizes that replace the Pack sizes for this Asset only; nil when the Asset uses the Pack sizes.
    let sizeOverride: [Int]?

    var id: String { name }
}
