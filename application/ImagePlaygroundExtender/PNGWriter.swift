import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes a `CGImage` to disk as PNG, creating missing folders. Overwrites an existing file.
enum PNGWriter {
    struct WriteError: Error, LocalizedError {
        let url: URL
        var errorDescription: String? { "Could not write a PNG to \(url.path)." }
    }

    static func write(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else { throw WriteError(url: url) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw WriteError(url: url) }
    }
}
