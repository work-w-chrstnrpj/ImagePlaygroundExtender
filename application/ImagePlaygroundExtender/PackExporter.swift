import CoreGraphics
import Foundation
import ImageIO

/// A step applied to the Raw image before it is resized; the app uses `BackgroundRemover`.
/// It never changes the file in `_raw/`, so it can be switched on later and re-exported without generating.
protocol RawProcessing: Sendable {
    /// Returns the image to resize, with an optional warning for this Asset. Throwing fails this Asset only.
    func process(_ raw: CGImage, asset: Asset, pack: Pack) async throws -> ProcessedRaw
}

struct ProcessedRaw: Sendable {
    let image: CGImage
    /// Shown in the export result, for example "no foreground found; background kept".
    var warning: String? = nil
}

/// A target size the Raw image is too small for; it is not written (we never upscale).
struct OversizeFlag: Sendable, Equatable {
    let asset: String
    let size: Int
    let rawWidth: Int
    let rawHeight: Int
}

/// A message about one Asset: a warning, or why it failed.
struct AssetMessage: Sendable, Equatable {
    let asset: String
    let message: String
}

/// What one export did. One Asset failing does not stop the others.
struct PackExportResult: Sendable, Equatable {
    /// `<root>/<pack name>/`.
    let folder: URL
    var written: [URL] = []
    var oversize: [OversizeFlag] = []
    var warnings: [AssetMessage] = []
    var failures: [AssetMessage] = []
    /// Assets with no picked Candidate (export only).
    var skipped: [String] = []
}

/// Why an export did not start. Nothing is written when one of these is thrown.
enum PackExportError: Error, Equatable, LocalizedError {
    /// The folder's marker names a different Pack (another id, or a Pack file path from before ids).
    case folderOwnedByAnotherPack(folder: String, owner: String)
    /// The folder exists, is not empty and has no marker, so this app did not make it.
    case folderNotCreatedByApp(folder: String)
    case cannotPrepareFolder(folder: String, reason: String)
    /// Re-export found no folder of this Pack to read `_raw/` from.
    case notExportedYet(folder: String)

    var errorDescription: String? {
        switch self {
        case .folderOwnedByAnotherPack(let folder, let owner):
            owner.hasPrefix("/")
                ? "Not exported: \(folder) was exported before Presets (its \(PackExporter.markerFileName) names the Pack file \(owner)). If it is this Pack's, delete \(folder)/\(PackExporter.markerFileName) to let this Preset use it; _raw/ is kept. Otherwise rename this Pack."
                : "Not exported: \(folder) belongs to another Pack (\(owner)). Rename this Pack, move that folder, or delete its \(PackExporter.markerFileName) file to release it."
        case .folderNotCreatedByApp(let folder):
            "Not exported: \(folder) already exists with files this app did not write. Rename this Pack or move that folder."
        case .cannotPrepareFolder(let folder, let reason):
            "Not exported: could not prepare \(folder): \(reason)"
        case .notExportedYet(let folder):
            "Nothing to re-export: \(folder) has no export of this Pack yet. Pick Candidates and export first."
        }
    }
}

/// Writes a Pack's picked Raw images and their resized PNGs. Layout (docs/pack-format.md "Output layout"):
/// `<root>/<pack>/_raw/<asset>.png`, `<root>/<pack>/<asset>-<size>.png`, and the marker `<root>/<pack>/.pack-source`.
/// Not tied to the main actor; file work runs on the caller's background task.
struct PackExporter: Sendable {
    static let rawFolderName = "_raw"
    static let markerFileName = ".pack-source"
    /// Inside `_raw/`: earlier Raw images replaced by a different pick. Never deleted by the app.
    static let previousFolderName = ".previous"

    static var defaultOutputRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Pictures/ImagePlaygroundExtender", directoryHint: .isDirectory)
    }

    let processing: any RawProcessing

    init(processing: any RawProcessing = BackgroundRemover()) {
        self.processing = processing
    }

    static func folder(for pack: Pack, in root: URL) -> URL {
        root.appending(path: pack.name, directoryHint: .isDirectory)
    }

    static func rawURL(for asset: Asset, in folder: URL) -> URL {
        folder.appending(path: rawFolderName, directoryHint: .isDirectory).appending(path: "\(asset.name).png")
    }

    static func sizedURL(for asset: Asset, size: Int, in folder: URL) -> URL {
        folder.appending(path: "\(asset.name)-\(size).png")
    }

    /// Saves each picked Raw image to `_raw/`, then writes it at every target size of its Asset.
    /// `raws` maps Asset id to the picked Candidate's image; Assets without one are skipped.
    func export(_ pack: Pack, raws: [Asset.ID: CGImage], to root: URL) async throws(PackExportError) -> PackExportResult {
        let folder = try claimFolder(for: pack, in: root)
        var result = PackExportResult(folder: folder)
        for asset in pack.assets {
            guard let raw = raws[asset.id] else {
                result.skipped.append(asset.name)
                continue
            }
            let rawURL = Self.rawURL(for: asset, in: folder)
            do {
                try saveRaw(raw, to: rawURL, asset: asset)
                result.written.append(rawURL)
            } catch {
                result.failures.append(AssetMessage(asset: asset.name, message: error.localizedDescription))
                continue
            }
            await writeSizes(of: raw, asset: asset, pack: pack, folder: folder, into: &result)
        }
        return result
    }

    /// Writes every target size again from the Raw images in `_raw/`, using `pack`'s current sizes. Never generates.
    func reexport(_ pack: Pack, from root: URL) async throws(PackExportError) -> PackExportResult {
        let folder = try existingFolder(for: pack, in: root)
        var result = PackExportResult(folder: folder)
        for asset in pack.assets {
            let rawURL = Self.rawURL(for: asset, in: folder)
            guard let source = CGImageSourceCreateWithURL(rawURL as CFURL, nil),
                  let raw = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                result.failures.append(AssetMessage(asset: asset.name, message: "No Raw image at \(rawURL.path); pick and export it first."))
                continue
            }
            await writeSizes(of: raw, asset: asset, pack: pack, folder: folder, into: &result)
        }
        return result
    }

    /// Writes the Raw image atomically. A different Raw already there is moved to `_raw/.previous/` first,
    /// because it is the only copy of that generation.
    private func saveRaw(_ raw: CGImage, to rawURL: URL, asset: Asset) throws {
        let data = try PNGWriter.pngData(raw, for: rawURL)
        let fileManager = FileManager.default
        if let existing = try? Data(contentsOf: rawURL) {
            guard existing != data else { return }
            let previous = rawURL.deletingLastPathComponent().appending(path: Self.previousFolderName, directoryHint: .isDirectory)
            try fileManager.createDirectory(at: previous, withIntermediateDirectories: true)
            let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeSeparator(.omitted))
            try fileManager.moveItem(at: rawURL, to: previous.appending(path: "\(asset.name)-\(stamp)-\(UUID().uuidString.prefix(4)).png"))
        }
        try PNGWriter.write(data, to: rawURL)
    }

    private func writeSizes(of raw: CGImage, asset: Asset, pack: Pack, folder: URL, into result: inout PackExportResult) async {
        let processed: ProcessedRaw
        do {
            processed = try await processing.process(raw, asset: asset, pack: pack)
        } catch {
            result.failures.append(AssetMessage(asset: asset.name, message: error.localizedDescription))
            return
        }
        if let warning = processed.warning {
            result.warnings.append(AssetMessage(asset: asset.name, message: warning))
        }
        let image = processed.image
        for size in pack.targetSizes(for: asset) {
            guard size <= min(image.width, image.height) else {
                result.oversize.append(OversizeFlag(asset: asset.name, size: size, rawWidth: image.width, rawHeight: image.height))
                continue
            }
            let url = Self.sizedURL(for: asset, size: size, in: folder)
            do {
                try PNGWriter.write(try Self.squareResize(image, to: size), to: url)
                result.written.append(url)
            } catch {
                result.failures.append(AssetMessage(asset: asset.name, message: error.localizedDescription))
            }
        }
    }

    /// Centre-crops to the largest square (aspect fill), then downscales to `size` x `size` with high-quality interpolation.
    static func squareResize(_ image: CGImage, to size: Int) throws -> CGImage {
        struct ResizeError: Error, LocalizedError {
            let size: Int
            var errorDescription: String? { "Could not resize the image to \(size)px." }
        }
        let side = min(image.width, image.height)
        let crop = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
        let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        // Keep the source's RGB colour space (for example Display P3) so neon colours are not clipped to sRGB.
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let square = image.cropping(to: crop),
              let context = CGContext(
                  data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space,
                  bitmapInfo: (hasAlpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
              ) else { throw ResizeError(size: size) }
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: size, height: size))
        guard let resized = context.makeImage() else { throw ResizeError(size: size) }
        return resized
    }

    /// The owner as recorded in the marker: the Pack's id, so a renamed Preset keeps its folders.
    /// Markers written before Packs had ids hold a Pack file path, which never matches an id, so such a folder
    /// is refused like any other Pack's (delete its marker to release it).
    private static func owner(of pack: Pack) -> String {
        pack.id.uuidString
    }

    /// The owner recorded in `folder`'s marker, if any.
    private static func recordedOwner(in folder: URL) -> String? {
        (try? String(contentsOf: folder.appending(path: markerFileName), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Compared without case (UUID text may be written in either case).
    private static func sameOwner(_ a: String, _ b: String) -> Bool {
        a.caseInsensitiveCompare(b) == .orderedSame
    }

    /// Makes sure `<root>/<pack>/` is this Pack's folder (AC7), creating it and its marker when new.
    private func claimFolder(for pack: Pack, in root: URL) throws(PackExportError) -> URL {
        let fileManager = FileManager.default
        let folder = Self.folder(for: pack, in: root)
        let owner = Self.owner(of: pack)
        if let recorded = Self.recordedOwner(in: folder) {
            guard Self.sameOwner(recorded, owner) else {
                throw .folderOwnedByAnotherPack(folder: folder.path, owner: recorded)
            }
            return folder
        }
        if let contents = try? fileManager.contentsOfDirectory(atPath: folder.path),
           contents.contains(where: { $0 != ".DS_Store" }) {
            throw .folderNotCreatedByApp(folder: folder.path)
        }
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            // Never overwrite a marker: if another export claimed the folder meanwhile, the check below catches it.
            try? Data((owner + "\n").utf8).write(to: folder.appending(path: Self.markerFileName), options: .withoutOverwriting)
        } catch {
            throw .cannotPrepareFolder(folder: folder.path, reason: error.localizedDescription)
        }
        guard let recorded = Self.recordedOwner(in: folder) else {
            throw .cannotPrepareFolder(folder: folder.path, reason: "could not write \(Self.markerFileName)")
        }
        guard Self.sameOwner(recorded, owner) else {
            throw .folderOwnedByAnotherPack(folder: folder.path, owner: recorded)
        }
        return folder
    }

    /// For re-export: `<root>/<pack>/` must already be this Pack's folder. Creates nothing.
    private func existingFolder(for pack: Pack, in root: URL) throws(PackExportError) -> URL {
        let folder = Self.folder(for: pack, in: root)
        guard let recorded = Self.recordedOwner(in: folder) else { throw .notExportedYet(folder: folder.path) }
        guard Self.sameOwner(recorded, Self.owner(of: pack)) else {
            throw .folderOwnedByAnotherPack(folder: folder.path, owner: recorded)
        }
        return folder
    }
}
