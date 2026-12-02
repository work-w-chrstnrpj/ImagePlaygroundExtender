import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Encodes a `CGImage` as PNG and writes it atomically, creating missing folders.
/// An existing file is replaced only once the new one is fully written.
enum PNGWriter {
    struct WriteError: Error, LocalizedError {
        let url: URL
        var errorDescription: String? { "Could not write a PNG to \(url.path)." }
    }

    static func write(_ image: CGImage, to url: URL) throws {
        try write(pngData(image, for: url), to: url)
    }

    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }

    /// PNG bytes for `image`; `url` only names the file in the error.
    static func pngData(_ image: CGImage, for url: URL) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData, UTType.png.identifier as CFString, 1, nil
        ) else { throw WriteError(url: url) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw WriteError(url: url) }
        return data as Data
    }
}
