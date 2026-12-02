import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Finds the foreground of an image. The seam between background removal and the Vision model.
protocol ForegroundMasking: Sendable {
    /// A grey mask the size of `image` (white = foreground, black = background), or nil when no foreground was found.
    func foregroundMask(for image: CGImage) async throws -> CGImage?
}

/// The on-device Vision foreground instance mask, all instances combined, scaled to the image's full size.
struct VisionForegroundMasker: ForegroundMasking {
    func foregroundMask(for image: CGImage) async throws -> CGImage? {
        let handler = ImageRequestHandler(image)
        guard let observation = try await handler.perform(GenerateForegroundInstanceMaskRequest()),
              !observation.allInstances.isEmpty else { return nil }
        let buffer = try observation.generateScaledMask(for: observation.allInstances, scaledToImageFrom: handler)
        let mask = CIImage(cvPixelBuffer: buffer)
        // No colour management: mask values are coverage, not colours.
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        guard let grey = context.createCGImage(mask, from: mask.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray()) else {
            throw BackgroundRemover.Failure(reason: "could not read the foreground mask")
        }
        return grey
    }
}

/// The Raw processing step for ticket 06. With the Pack's `removeBackground` on, it cuts the foreground out
/// so the background is transparent; with it off, or when no foreground is found, it returns the image opaque.
struct BackgroundRemover: RawProcessing {
    static let noForegroundWarning = "No foreground found; background kept."

    struct Failure: Error, LocalizedError {
        let reason: String
        var errorDescription: String? { "Background removal failed: \(reason)." }
    }

    let masker: any ForegroundMasking

    init(masker: any ForegroundMasking = VisionForegroundMasker()) {
        self.masker = masker
    }

    func process(_ raw: CGImage, asset: Asset, pack: Pack) async throws -> ProcessedRaw {
        guard pack.removeBackground else { return ProcessedRaw(image: try Self.opaque(raw)) }
        guard let mask = try await masker.foregroundMask(for: raw) else {
            return ProcessedRaw(image: try Self.opaque(raw), warning: Self.noForegroundWarning)
        }
        return ProcessedRaw(image: try Self.applying(mask, to: raw))
    }

    /// `image` at full size with an alpha channel taken from `mask` (a grey image, stretched to fit if its size differs).
    static func applying(_ mask: CGImage, to image: CGImage) throws -> CGImage {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let context = context(width: image.width, height: image.height, alpha: .premultipliedLast) else {
            throw Failure(reason: "could not make an image with transparency")
        }
        context.clip(to: bounds, mask: mask)
        context.draw(image, in: bounds)
        guard let cut = context.makeImage() else { throw Failure(reason: "could not make an image with transparency") }
        return cut
    }

    /// `image` with no alpha channel, so every exported pixel is opaque (any transparent pixels become black).
    /// Returned as is when it has none.
    static func opaque(_ image: CGImage) throws -> CGImage {
        guard ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) else { return image }
        guard let context = context(width: image.width, height: image.height, alpha: .noneSkipLast) else {
            throw Failure(reason: "could not make an opaque image")
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let flat = context.makeImage() else { throw Failure(reason: "could not make an opaque image") }
        return flat
    }

    private static func context(width: Int, height: Int, alpha: CGImageAlphaInfo) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue
        )
    }
}
