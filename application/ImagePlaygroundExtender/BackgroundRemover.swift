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
    /// No colour management: mask values are coverage, not colours. `CIContext` is thread-safe, so one is shared.
    private static let maskContext = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    func foregroundMask(for image: CGImage) async throws -> CGImage? {
        let handler = ImageRequestHandler(image)
        guard let observation = try await handler.perform(GenerateForegroundInstanceMaskRequest()),
              !observation.allInstances.isEmpty else { return nil }
        let buffer = try observation.generateScaledMask(for: observation.allInstances, scaledToImageFrom: handler)
        let mask = CIImage(cvPixelBuffer: buffer)
        guard let grey = Self.maskContext.createCGImage(mask, from: mask.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray()) else {
            throw BackgroundRemover.Failure(reason: "could not read the foreground mask")
        }
        return grey
    }
}

/// The Raw processing step for ticket 06. With the Pack's `removeBackground` on, it cuts the foreground out
/// so the background is transparent; with it off, or when no foreground is found, it returns the image opaque.
struct BackgroundRemover: RawProcessing {
    static let noForegroundWarning = "No foreground found; background kept."
    /// Start of the warning when the mask could not be made (for example Vision unavailable); the reason follows.
    static let maskFailedWarning = "Background removal unavailable; background kept"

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
        let mask: CGImage?
        do {
            mask = try await masker.foregroundMask(for: raw)
        } catch {
            // Like "no foreground": keep the Asset with its background rather than fail it.
            return ProcessedRaw(image: try Self.opaque(raw), warning: "\(Self.maskFailedWarning): \(error.localizedDescription)")
        }
        guard let mask else {
            return ProcessedRaw(image: try Self.opaque(raw), warning: Self.noForegroundWarning)
        }
        return ProcessedRaw(image: try Self.applying(mask, to: raw))
    }

    /// `image` at full size with an alpha channel taken from `mask` (a grey image, stretched to fit if its size differs).
    static func applying(_ mask: CGImage, to image: CGImage) throws -> CGImage {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let context = context(like: image, alpha: .premultipliedLast) else {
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
        guard let context = context(like: image, alpha: .noneSkipLast) else {
            throw Failure(reason: "could not make an opaque image")
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let flat = context.makeImage() else { throw Failure(reason: "could not make an opaque image") }
        return flat
    }

    /// A context the size of `image` in its RGB colour space (for example Display P3), so neon colours are not clipped to sRGB.
    private static func context(like image: CGImage, alpha: CGImageAlphaInfo) -> CGContext? {
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: alpha.rawValue
        )
    }
}
