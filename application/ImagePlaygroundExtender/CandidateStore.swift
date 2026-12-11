import CoreGraphics
import Foundation
import ImageIO

/// Keeps a Preset's Candidates on disk as they arrive, so quitting, a crash or a restart loses none (ticket 18#AC2).
/// One folder per Asset under `folder`: `prompt.txt` (the Asset prompt the images were made for), `pick.txt` (the
/// picked Candidate's id) and one `<sequence>-<id>.png` per Candidate. Images made for another prompt are not read back.
struct CandidateStore: Sendable {
    let folder: URL

    /// Every Candidate kept for `asset`, oldest first, and the pick; empty when none, or when they were made for another prompt.
    func load(_ asset: Asset) -> (candidates: [Candidate], pick: Candidate.ID?) {
        let assetFolder = folder(for: asset)
        guard (try? String(contentsOf: assetFolder.appending(path: "prompt.txt"), encoding: .utf8)) == asset.prompt else { return ([], nil) }
        let files = ((try? FileManager.default.contentsOfDirectory(at: assetFolder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let candidates = files.compactMap { file -> Candidate? in
            guard let id = Self.id(of: file),
                  let image = CGImageSourceCreateWithURL(file as CFURL, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) })
            else { return nil }
            return Candidate(id: id, image: image)
        }
        let pick = (try? String(contentsOf: assetFolder.appending(path: "pick.txt"), encoding: .utf8)).flatMap(UUID.init(uuidString:))
        return (candidates, candidates.contains { $0.id == pick } ? pick : nil)
    }

    /// Writes the Candidates of `asset` that are not on disk yet. Kept images made for another prompt are dropped first.
    func save(_ candidates: [Candidate], for asset: Asset) {
        let assetFolder = folder(for: asset)
        let manager = FileManager.default
        let promptFile = assetFolder.appending(path: "prompt.txt")
        if (try? String(contentsOf: promptFile, encoding: .utf8)) != asset.prompt { remove(asset.name) }
        try? manager.createDirectory(at: assetFolder, withIntermediateDirectories: true)
        try? Data(asset.prompt.utf8).write(to: promptFile, options: .atomic)
        let existing = ((try? manager.contentsOfDirectory(at: assetFolder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "png" }
        let kept = Set(existing.compactMap(Self.id(of:)))
        var sequence = existing.count
        for candidate in candidates where !kept.contains(candidate.id) {
            sequence += 1
            let file = assetFolder.appending(path: String(format: "%04d-", sequence) + candidate.id.uuidString + ".png")
            try? PNGWriter.write(candidate.image, to: file)
        }
    }

    /// Records the pick of `asset`, or clears it.
    func savePick(_ id: Candidate.ID?, for asset: Asset) {
        let file = folder(for: asset).appending(path: "pick.txt")
        if let id {
            try? Data(id.uuidString.utf8).write(to: file, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Forgets every image kept for the Asset named `name`.
    func remove(_ name: String) {
        try? FileManager.default.removeItem(at: folder.appending(path: name, directoryHint: .isDirectory))
    }

    private func folder(for asset: Asset) -> URL {
        folder.appending(path: asset.name, directoryHint: .isDirectory)
    }

    /// The Candidate id in a `<sequence>-<id>.png` file name.
    private static func id(of file: URL) -> UUID? {
        let base = file.deletingPathExtension().lastPathComponent
        guard let dash = base.firstIndex(of: "-") else { return nil }
        return UUID(uuidString: String(base[base.index(after: dash)...]))
    }
}
