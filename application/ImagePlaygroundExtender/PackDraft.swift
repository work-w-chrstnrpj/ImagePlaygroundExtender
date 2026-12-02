import Foundation

/// A Pack as the owner edits it: every value as typed, not yet validated. `PackValidator` turns it into a `Pack`.
/// It is also what a Preset file and an exported Pack JSON file hold (docs/pack-format.md), so an invalid draft
/// can still be saved while the owner is typing.
struct PackDraft: Sendable, Equatable, Identifiable {
    /// Stable identity; owns the export folder (docs/pack-format.md "Output layout").
    var id: UUID
    var name: String
    var stylePrompt: String
    /// Absolute path of the reference image, or blank for none.
    var referenceImagePath: String
    var sizes: [Int]
    var removeBackground: Bool
    var assets: [AssetDraft]

    /// A small valid Pack for a new Preset.
    static func starter(name: String) -> PackDraft {
        PackDraft(
            id: UUID(),
            name: name,
            stylePrompt: "flat app icon, simple shapes, soft colours",
            referenceImagePath: "",
            sizes: [64, 128, 256],
            removeBackground: false,
            assets: [AssetDraft(name: "home", prompt: "a small house")]
        )
    }

    /// The Pack JSON for this draft, in the documented file format. Optional fields are left out when unset.
    func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(PackJSON(self))
    }
}

/// One Asset as the owner edits it.
struct AssetDraft: Sendable, Equatable, Identifiable {
    /// Editor identity only (for lists and per-field input); not saved, so a reloaded draft gets new ones.
    var id = UUID()
    var name: String
    var prompt: String
    /// Sizes that replace the Pack sizes for this Asset; nil means use the Pack sizes.
    var sizes: [Int]? = nil
}

/// The encoded shape of a draft; key names match docs/pack-format.md.
private struct PackJSON: Encodable {
    struct AssetJSON: Encodable {
        let name: String
        let prompt: String
        let sizes: [Int]?
    }

    let id: UUID
    let name: String
    let stylePrompt: String
    let referenceImage: String?
    let sizes: [Int]
    let removeBackground: Bool
    let assets: [AssetJSON]

    init(_ draft: PackDraft) {
        id = draft.id
        name = draft.name
        stylePrompt = draft.stylePrompt
        let reference = draft.referenceImagePath.trimmingCharacters(in: .whitespacesAndNewlines)
        referenceImage = reference.isEmpty ? nil : reference
        sizes = draft.sizes
        removeBackground = draft.removeBackground
        assets = draft.assets.map { AssetJSON(name: $0.name, prompt: $0.prompt, sizes: $0.sizes) }
    }
}
