import Foundation

/// Saved Presets: one Pack JSON file per Preset, `<folder>/<id>.json`, in the same format as import and export
/// (docs/pack-format.md). A Preset's display name is its Pack `name`. Drafts are stored as they are, valid or not,
/// so edits can auto-save while the owner types. Every write is atomic.
struct PresetStore: Sendable {
    /// `~/Library/Application Support/ImagePlaygroundExtender/Presets/`.
    static var defaultFolder: URL {
        URL.applicationSupportDirectory.appending(path: "ImagePlaygroundExtender/Presets", directoryHint: .isDirectory)
    }

    let folder: URL

    init(folder: URL = PresetStore.defaultFolder) {
        self.folder = folder
    }

    /// Every saved Preset, sorted by name ignoring case. A Preset is identified by its file name (`<uuid>.json`),
    /// which wins over any `id` inside, so a file without one keeps a stable id and stays deletable.
    /// Files whose name is not a UUID (a Finder copy, notes) and files that cannot be read are skipped.
    func list() -> [PackDraft] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { file -> PackDraft? in
                guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                      var draft = try? PackLoader.draft(from: file, nameFromFile: false) else { return nil }
                draft.id = id
                return draft
            }
            .sorted(by: Self.displayOrder)
    }

    static func displayOrder(_ a: PackDraft, _ b: PackDraft) -> Bool {
        switch a.name.localizedCaseInsensitiveCompare(b.name) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: a.id.uuidString < b.id.uuidString
        }
    }

    func save(_ draft: PackDraft) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try draft.jsonData().write(to: url(for: draft.id), options: .atomic)
    }

    func delete(id: UUID) throws {
        try FileManager.default.removeItem(at: url(for: id))
        try? FileManager.default.removeItem(at: marksFile(for: id))
        try? FileManager.default.removeItem(at: imagesFolder(for: id))
    }

    /// Saves a copy of `draft` under a new id, named `<name> copy` (or `<name> copy 2`, ...), and returns it.
    func duplicate(_ draft: PackDraft) throws -> PackDraft {
        var copy = draft
        copy.id = UUID()
        copy.name = uniqueName(startingWith: "\(draft.name) copy")
        try save(copy)
        return copy
    }

    /// Reads and validates a Pack JSON file (the same errors as loading it), then saves it as a new Preset.
    /// A file without an `id`, or with the id of an existing Preset, gets a new id, so nothing is overwritten.
    /// A name another Preset uses becomes `<name> 2`, `<name> 3`, ..., so the two never share an export folder.
    func importPack(from url: URL) throws -> PackDraft {
        try importDraft(PackLoader.draft(from: url))
    }

    /// Validates `draft` and saves it as a new Preset, with the id and name rules of `importPack`.
    func importDraft(_ draft: PackDraft) throws -> PackDraft {
        var draft = draft
        _ = try PackValidator.validate(draft)
        if FileManager.default.fileExists(atPath: self.url(for: draft.id).path) {
            draft.id = UUID()
        }
        draft.name = uniqueName(startingWith: draft.name)
        try save(draft)
        return draft
    }

    /// Writes `draft` as a Pack JSON file at `url` (atomically), keeping its id.
    func export(_ draft: PackDraft, to url: URL) throws {
        try draft.jsonData().write(to: url, options: .atomic)
    }

    /// `base`, or `base 2`, `base 3`, ... : the first name no saved Preset uses (ignoring case).
    func uniqueName(startingWith base: String) -> String {
        let taken = Set(list().map { $0.name.lowercased() })
        var candidate = base
        var number = 2
        while taken.contains(candidate.lowercased()) {
            candidate = "\(base) \(number)"
            number += 1
        }
        return candidate
    }

    /// Where a Preset's check marks are kept (ticket 17): `<folder>/.marks/<id>.json`, beside the Preset files but not listed with them.
    func marksFile(for id: UUID) -> URL {
        folder.appending(path: ".marks", directoryHint: .isDirectory).appending(path: "\(id.uuidString).json")
    }

    /// Where the Candidates of Preset `id` are kept on disk (ticket 18#AC2).
    func imagesFolder(for id: UUID) -> URL {
        folder.appending(path: ".images", directoryHint: .isDirectory).appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    /// The saved queue of Assets stopped by the daily limit (ticket 18#AC3).
    var resumeQueueFile: URL {
        folder.appending(path: ".resume-queue.json")
    }

    private func url(for id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).json")
    }
}
