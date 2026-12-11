import Foundation
import Observation

/// State behind the window: the saved Presets, the selected Preset's draft, its live validation, and the run
/// session for it. Every edit is validated with `PackValidator` (the rules and messages used for files) and saved
/// at once through `PresetStore`; a valid edit goes straight into the session, so the next Generate or Export uses it.
@MainActor
@Observable
final class PresetLibraryModel {
    /// Saved Presets in display order.
    private(set) var presets: [PackDraft] = []
    private(set) var selectedID: UUID?
    /// The selected draft as validated; nil while it is invalid or nothing is selected.
    private(set) var pack: Pack?
    /// Why the selected draft is invalid, worded as when loading a file; nil when valid.
    private(set) var errorMessage: String?
    /// The last import, export or save problem; nil when the last one worked.
    private(set) var storeError: String?
    /// Set while another Preset uses the selected Preset's name (ignoring case): their exports would share a folder,
    /// so the second export would be refused.
    private(set) var nameWarning: String?
    /// The run for the selected Preset. Kept (with its Candidates) while an edit makes the draft invalid;
    /// nil only when the selected draft has never been valid.
    private(set) var session: PackSession?
    /// Called when the selected Preset's run stops at Apple's daily limit: the Preset and the Assets it did not make (ticket 18).
    var onDailyLimit: (@MainActor (_ preset: PackDraft, _ assetsLeft: [String]) -> Void)?

    private let store: PresetStore
    private let generator: any ImageGenerating
    private let outputRoot: URL
    private let exporter: PackExporter
    /// Sizes text as typed, so typing `64, ` is not reformatted; parsed on every change. Key nil is the Pack
    /// sizes, otherwise an Asset's editor id. Cleared when another Preset is selected.
    private var sizeInputs: [UUID?: String] = [:]

    init(
        store: PresetStore = PresetStore(),
        generator: any ImageGenerating = ImageCreatorGenerator(),
        outputRoot: URL = PackExporter.defaultOutputRoot,
        exporter: PackExporter = PackExporter()
    ) {
        self.store = store
        self.generator = generator
        self.outputRoot = outputRoot
        self.exporter = exporter
        presets = store.list()
        if presets.isEmpty {
            newPreset()
        } else {
            select(presets.first?.id)
        }
    }

    /// The selected Preset's draft.
    var draft: PackDraft? {
        presets.first { $0.id == selectedID }
    }

    var canGenerate: Bool { pack != nil && session?.isRunning == false }
    var canExport: Bool { pack != nil && session.map { !$0.isRunning && !$0.isExporting } == true }

    // MARK: Presets

    func select(_ id: UUID?) {
        guard id != selectedID else { return }
        session?.cancel()
        session = nil
        sizeInputs = [:]
        selectedID = presets.contains { $0.id == id } ? id : nil
        revalidate()
    }

    /// Adds a starter Preset with an unused name and selects it.
    func newPreset() {
        let starter = PackDraft.starter(name: store.uniqueName(startingWith: "New Pack"))
        attempt { try store.save(starter) }
        add(starter)
    }

    /// Saves a copy of the selected Preset (new id, `<name> copy`) and selects it.
    func duplicateSelected() {
        guard let draft else { return }
        attempt { add(try store.duplicate(draft)) }
    }

    func delete(id: UUID) {
        attempt {
            try store.delete(id: id)
            presets.removeAll { $0.id == id }
            if id == selectedID { select(presets.first?.id) }
        }
    }

    // MARK: Editing

    /// Changes the selected draft, saves it, and re-validates. A valid result updates the session's Pack.
    func edit(_ change: (inout PackDraft) -> Void) {
        guard let index = presets.firstIndex(where: { $0.id == selectedID }) else { return }
        let before = presets[index]
        change(&presets[index])
        let after = presets[index]
        // A size list set directly replaces whatever text was typed for it.
        if after.sizes != before.sizes { sizeInputs[nil] = nil }
        for asset in after.assets where before.assets.first(where: { $0.id == asset.id })?.sizes != asset.sizes {
            sizeInputs[asset.id] = nil
        }
        attempt { try store.save(after) }
        // Re-sort only when a name changed, so the sidebar does not shuffle while other fields are typed.
        if after.name != before.name { presets.sort(by: PresetStore.displayOrder) }
        revalidate()
    }

    /// The sizes text to show: as typed, or the saved sizes joined with commas. `asset` nil means the Pack sizes.
    func sizesText(forAsset asset: UUID?) -> String {
        if let typed = sizeInputs[asset] { return typed }
        let sizes = asset == nil ? draft?.sizes : draft?.assets.first { $0.id == asset }?.sizes
        return sizes?.map(String.init).joined(separator: ", ") ?? ""
    }

    /// Takes sizes typed as text. Parsed sizes go into the draft; text that does not parse shows the same error
    /// as a wrong value in a file. Blank per-Asset sizes mean "use the Pack sizes".
    func setSizesText(_ text: String, forAsset asset: UUID?) {
        if let parsed = try? PackValidator.parseSizes(text, field: "sizes") {
            if let asset {
                editAsset(id: asset) { $0.sizes = parsed.isEmpty ? nil : parsed }
            } else {
                edit { $0.sizes = parsed }
            }
        }
        // Set after the edit, which drops typed text for sizes it changed.
        sizeInputs[asset] = text
        revalidate()
    }

    /// Changes one Asset of the selected draft, found by its editor id.
    func editAsset(id: UUID, _ change: (inout AssetDraft) -> Void) {
        edit { draft in
            guard let index = draft.assets.firstIndex(where: { $0.id == id }) else { return }
            change(&draft.assets[index])
        }
    }

    func addAsset() {
        edit { $0.assets.append(AssetDraft(name: "", prompt: "")) }
    }

    func removeAsset(id: UUID) {
        edit { $0.assets.removeAll { $0.id == id } }
        sizeInputs[id] = nil
    }

    // MARK: Import and export

    /// Reads a Pack JSON file into a new Preset and selects it; an invalid file sets `storeError` and adds nothing.
    func importPack(from url: URL) {
        attempt { add(try store.importPack(from: url)) }
    }

    /// Saves a Pack sent by an agent as a new Preset and selects it (ticket 10). Nil, with `storeError`, if refused.
    @discardableResult
    func importDraft(_ draft: PackDraft) -> PackDraft? {
        var saved: PackDraft?
        attempt {
            let draft = try store.importDraft(draft)
            add(draft)
            saved = draft
        }
        return saved
    }

    /// Replaces the selected draft with `draft`, keeping the selected Preset's id (an agent's update, ticket 10).
    func replaceSelected(with draft: PackDraft) {
        edit { current in
            let id = current.id
            current = draft
            current.id = id
        }
    }

    /// Writes the Preset `id` as a Pack JSON file without changing the selection (an agent's export, ticket 10).
    func exportPack(id: UUID, to url: URL) {
        guard let draft = presets.first(where: { $0.id == id }) else { return }
        attempt { try store.export(draft, to: url) }
    }

    /// Writes the selected Preset as a Pack JSON file.
    func exportPack(to url: URL) {
        guard let draft else { return }
        attempt { try store.export(draft, to: url) }
    }

    // MARK: Private

    /// Lists and selects a Preset the store has just saved.
    private func add(_ draft: PackDraft) {
        presets.append(draft)
        presets.sort(by: PresetStore.displayOrder)
        select(draft.id)
    }

    private func attempt(_ work: () throws -> Void) {
        do {
            try work()
            storeError = nil
        } catch let error as PackError {
            storeError = error.message
        } catch {
            storeError = error.localizedDescription
        }
    }

    private func revalidate() {
        guard let draft else {
            pack = nil
            errorMessage = nil
            nameWarning = nil
            return
        }
        let name = draft.name.trimmingCharacters(in: .whitespaces)
        let clash = !name.isEmpty && presets.contains {
            $0.id != draft.id && $0.name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame
        }
        nameWarning = clash ? "Another Preset is also named '\(name)'. They would export into the same folder, so rename one." : nil
        do throws(PackError) {
            try checkTypedSizes(in: draft)
            let valid = try PackValidator.validate(draft)
            pack = valid
            errorMessage = nil
            if let session {
                session.update(pack: valid)
            } else {
                let created = PackSession(
                    pack: valid, generator: generator, outputRoot: outputRoot, exporter: exporter,
                    marksFile: store.marksFile(for: draft.id),
                    candidateStore: CandidateStore(folder: store.imagesFolder(for: draft.id))
                )
                let presetID = draft.id
                created.onDailyLimit = { [weak self] left in
                    guard let self, let preset = presets.first(where: { $0.id == presetID }) else { return }
                    onDailyLimit?(preset, left)
                }
                // Images exported earlier count as generated (ticket 17).
                created.loadEarlierExports()
                session = created
            }
        } catch {
            pack = nil
            errorMessage = error.message
        }
    }

    /// Typed sizes that do not parse, reported with their field path like a wrong value in a file.
    private func checkTypedSizes(in draft: PackDraft) throws(PackError) {
        if let text = sizeInputs[nil] { _ = try PackValidator.parseSizes(text, field: "sizes") }
        for (index, asset) in draft.assets.enumerated() {
            if let text = sizeInputs[asset.id] { _ = try PackValidator.parseSizes(text, field: "assets[\(index)].sizes") }
        }
    }
}
