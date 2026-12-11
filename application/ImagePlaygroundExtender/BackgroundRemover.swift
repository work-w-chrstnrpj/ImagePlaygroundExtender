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
        // Ticket 15: when the subject fills the image (an app-icon tile), Vision can take the tile for background and
        // keep only the symbol on it. If the mask removes much more than the plain background around the edges,
        // clear only that edge background instead, so the tile stays whole.
        let edge = try EdgeBackground(of: raw)
        guard edge.removedBeyondEdgeBackground(by: mask) > Self.cutIntoSubjectLimit else {
            // Ticket 19: Vision's mask can bite ragged notches out of a tile's corners; put those bites back.
            let healed = try edge.healingBites(in: mask, size: (raw.width, raw.height)) ?? mask
            return ProcessedRaw(image: try Self.applying(healed, to: raw))
        }
        guard edge.clearedShare >= Self.minimumEdgeBackground else {
            return ProcessedRaw(image: try Self.opaque(raw), warning: Self.cutIntoSubjectKeptWarning)
        }
        return ProcessedRaw(image: try Self.applying(try edge.keepMask(), to: raw), warning: Self.cutIntoSubjectWarning)
    }

    /// Share of the image the mask may remove beyond the plain edge background before it counts as cutting into the subject.
    static let cutIntoSubjectLimit = 0.10
    /// Below this share of plain edge background there is nothing worth clearing, so the background is kept.
    /// Well above the one-pixel ring at the image's edges, which always counts as edge background (under 1% at the analysis size).
    static let minimumEdgeBackground = 0.02
    static let cutIntoSubjectWarning = "The background cut-out would have removed part of the image; cleared only the plain background around its edges."
    static let cutIntoSubjectKeptWarning = "The background cut-out would have removed part of the image; background kept."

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

/// The plain background around an image (ticket 15): every pixel reachable from the image's edges through pixels
/// whose colour stays close to the edge pixel the fill started from and changes little from step to step.
/// A tile or subject with a clear edge stops the fill, so what is inside it is never cleared.
struct EdgeBackground {
    let width: Int
    let height: Int
    /// Row-major from the top-left, true where the pixel is plain edge background.
    let cleared: [Bool]
    /// The analysed image as sRGB RGBA bytes, top row first (empty when built from `cleared` alone).
    let pixels: [UInt8]

    /// Largest change per channel (0–255) between neighbouring background pixels, so soft gradients and shadows are followed.
    static let stepTolerance = 10
    /// Largest difference per channel (0–255) from the edge pixel the fill started from.
    static let seedTolerance = 48

    init(width: Int, height: Int, cleared: [Bool], pixels: [UInt8] = []) {
        self.width = width
        self.height = height
        self.cleared = cleared
        self.pixels = pixels
    }

    /// Mask value (0–255) from which a pixel counts as fully kept when healing bites.
    static let fullyKept: UInt8 = 250

    /// The fill runs on a copy at most this many pixels wide or high; the mask is stretched back (smoothly) when applied.
    static let analysisSize = 512

    init(of image: CGImage) throws {
        let scale = min(1, Double(Self.analysisSize) / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        let pixels = try Self.rgba(image, width: width, height: height)
        var cleared = [Bool](repeating: false, count: width * height)
        var seed = [Int32](repeating: -1, count: width * height)
        var stack: [Int] = []
        stack.reserveCapacity(width * 4)
        func close(_ a: Int, _ b: Int, _ tolerance: Int) -> Bool {
            abs(Int(pixels[a * 4]) - Int(pixels[b * 4])) <= tolerance
                && abs(Int(pixels[a * 4 + 1]) - Int(pixels[b * 4 + 1])) <= tolerance
                && abs(Int(pixels[a * 4 + 2]) - Int(pixels[b * 4 + 2])) <= tolerance
        }
        for x in 0..<width { for index in [x, (height - 1) * width + x] where !cleared[index] {
            cleared[index] = true; seed[index] = Int32(index); stack.append(index)
        } }
        for y in 0..<height { for index in [y * width, y * width + width - 1] where !cleared[index] {
            cleared[index] = true; seed[index] = Int32(index); stack.append(index)
        } }
        while let index = stack.popLast() {
            let x = index % width, y = index / width
            let origin = Int(seed[index])
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < width && ny < height {
                let next = ny * width + nx
                guard !cleared[next], close(next, index, Self.stepTolerance), close(next, origin, Self.seedTolerance) else { continue }
                cleared[next] = true
                seed[next] = Int32(origin)
                stack.append(next)
            }
        }
        self.init(width: width, height: height, cleared: cleared, pixels: pixels)
    }

    /// Ticket 19: `mask` (grey, white = keep) with its bites into the subject put back, at `size`; nil when it has none.
    /// A bite is a removed or partly removed patch that is not plain edge background and that the kept subject runs into smoothly:
    /// the fill grows the kept area through such pixels with the same tolerances as the edge fill. A hard edge (a hole
    /// in the subject, a shadow below it) stops the fill, so real cut-outs stay removed.
    func healingBites(in mask: CGImage, size: (width: Int, height: Int)) throws -> CGImage? {
        guard pixels.count == width * height * 4, let grey = Self.grey(mask, width: width, height: height) else { return nil }
        // Only fully kept pixels start the fill; partly kept ones (Vision's soft bite edges) can be healed too.
        var kept = grey.map { $0 >= Self.fullyKept }
        var healed = [Bool](repeating: false, count: kept.count)
        var seed = [Int32](repeating: -1, count: kept.count)
        var stack: [Int] = []
        func close(_ a: Int, _ b: Int, _ tolerance: Int) -> Bool {
            abs(Int(pixels[a * 4]) - Int(pixels[b * 4])) <= tolerance
                && abs(Int(pixels[a * 4 + 1]) - Int(pixels[b * 4 + 1])) <= tolerance
                && abs(Int(pixels[a * 4 + 2]) - Int(pixels[b * 4 + 2])) <= tolerance
        }
        func neighbours(_ index: Int) -> [Int] {
            let x = index % width, y = index / width
            return [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                .filter { $0.0 >= 0 && $0.1 >= 0 && $0.0 < width && $0.1 < height }
                .map { $0.1 * width + $0.0 }
        }
        for index in kept.indices where kept[index] && !cleared[index]
            && neighbours(index).contains(where: { !kept[$0] && !cleared[$0] }) {
            seed[index] = Int32(index)
            stack.append(index)
        }
        var count = 0
        while let index = stack.popLast() {
            let origin = Int(seed[index])
            for next in neighbours(index) where !kept[next] && !cleared[next] {
                guard close(next, index, Self.stepTolerance), close(next, origin, Self.seedTolerance) else { continue }
                kept[next] = true
                healed[next] = true
                seed[next] = Int32(origin)
                stack.append(next)
                count += 1
            }
        }
        guard count > 0 else { return nil }
        // Vision's mask at full size, lightened by the healed patches (stretched smoothly from the analysis size).
        let patches = healed.map { $0 ? UInt8(255) : UInt8(0) }
        guard let provider = CGDataProvider(data: Data(patches) as CFData),
              let patchImage = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ),
              let context = CGContext(
                data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
              ) else { throw BackgroundRemover.Failure(reason: "could not heal the foreground mask") }
        let bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        context.interpolationQuality = .medium
        context.draw(mask, in: bounds)
        context.setBlendMode(.lighten)
        context.draw(patchImage, in: bounds)
        guard let result = context.makeImage() else { throw BackgroundRemover.Failure(reason: "could not heal the foreground mask") }
        return result
    }

    /// Share of the image that is plain edge background.
    var clearedShare: Double {
        Double(cleared.lazy.filter { $0 }.count) / Double(max(cleared.count, 1))
    }

    /// Share of the image that `mask` (grey, white = keep; stretched to this size) removes outside the plain edge background.
    func removedBeyondEdgeBackground(by mask: CGImage) -> Double {
        guard let grey = Self.grey(mask, width: width, height: height) else { return 0 }
        var removed = 0
        for index in 0..<cleared.count where !cleared[index] && grey[index] < 128 { removed += 1 }
        return Double(removed) / Double(max(cleared.count, 1))
    }

    /// A grey mask that keeps everything except the plain edge background.
    func keepMask() throws -> CGImage {
        let bytes = cleared.map { $0 ? UInt8(0) : UInt8(255) }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let mask = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { throw BackgroundRemover.Failure(reason: "could not make the edge mask") }
        return mask
    }

    /// The image as sRGB RGBA bytes at `width`×`height`, top row first.
    private static func rgba(_ image: CGImage, width: Int, height: Int) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw BackgroundRemover.Failure(reason: "could not read the image") }
        return bytes
    }

    /// `mask` as grey bytes at `width`×`height`, top row first.
    private static func grey(_ mask: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? bytes : nil
    }
}
