import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import ImagePlaygroundExtender

private func rgbContext(_ size: Int) -> CGContext {
    CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
}

private func greyContext(_ size: Int) -> CGContext {
    CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
    )!
}

private let tileRect = CGRect(x: 128, y: 128, width: 768, height: 768)

/// Like the cyberpunk icons: a dark navy rounded tile on white, with a neon ring on it.
private func neonTile() -> CGImage {
    let context = rgbContext(1024)
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.setFillColor(red: 0.01, green: 0.01, blue: 0.08, alpha: 1)
    context.addPath(CGPath(roundedRect: tileRect, cornerWidth: 110, cornerHeight: 110, transform: nil))
    context.fillPath()
    context.setStrokeColor(red: 0.2, green: 0.9, blue: 1, alpha: 1)
    context.setLineWidth(12)
    context.strokeEllipse(in: CGRect(x: 300, y: 300, width: 424, height: 424))
    return context.makeImage()!
}

/// Vision-like mask of the tile with a bite out of its lower-left corner (CG origin is bottom-left).
private func bittenTileMask() -> CGImage {
    let context = greyContext(1024)
    context.setFillColor(gray: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.setFillColor(gray: 1, alpha: 1)
    context.addPath(CGPath(roundedRect: tileRect, cornerWidth: 110, cornerHeight: 110, transform: nil))
    context.fillPath()
    context.setFillColor(gray: 0, alpha: 1)
    context.fillEllipse(in: CGRect(x: 110, y: 110, width: 100, height: 140)) // the bite, from y 774 to 914 from the top
    return context.makeImage()!
}

/// A red ring on light grey: the grey seen through its hole is background behind a hard edge.
private func ring() -> CGImage {
    let context = rgbContext(1024)
    context.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
    context.fillEllipse(in: CGRect(x: 212, y: 212, width: 600, height: 600))
    context.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
    context.fillEllipse(in: CGRect(x: 412, y: 412, width: 200, height: 200))
    return context.makeImage()!
}

/// The ring's mask: the ring only, its hole removed.
private func ringMask() -> CGImage {
    let context = greyContext(1024)
    context.setFillColor(gray: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.setFillColor(gray: 1, alpha: 1)
    context.fillEllipse(in: CGRect(x: 212, y: 212, width: 600, height: 600))
    context.setFillColor(gray: 0, alpha: 1)
    context.fillEllipse(in: CGRect(x: 412, y: 412, width: 200, height: 200))
    return context.makeImage()!
}

private struct FixedMask: ForegroundMasking {
    let mask: CGImage?
    func foregroundMask(for image: CGImage) async throws -> CGImage? { mask }
}

/// Alpha (0–255) of the pixel at `x`, `y` from the top-left.
private func alpha(_ image: CGImage, _ x: Int, _ y: Int) -> UInt8 {
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    return pixel[3]
}

private let pack = Pack(
    name: "neon", stylePrompt: "neon", referenceImageURL: nil, sizes: [64], removeBackground: true,
    assets: [Asset(name: "search", prompt: "a magnifying glass", sizeOverride: nil)], id: UUID()
)

private func remove(_ image: CGImage, masker: any ForegroundMasking) async throws -> ProcessedRaw {
    try await BackgroundRemover(masker: masker).process(image, asset: pack.assets[0], pack: pack)
}

@Suite("image-playground-extender/19 background removal keeps tile corners whole")
struct TileCornerTests {

    @Test("image-playground-extender/19#AC1 a bite the mask takes out of a tile's corner is healed; the background around it stays transparent")
    func biteHealed() async throws {
        let result = try await remove(neonTile(), masker: FixedMask(mask: bittenTileMask()))
        #expect(result.warning == nil)
        let image = result.image
        for (x, y) in [(150, 820), (170, 860), (200, 800), (512, 512), (512, 300)] {
            #expect(alpha(image, x, y) >= 247, "tile pixel (\(x), \(y)) was cut away")
        }
        for (x, y) in [(5, 5), (60, 820), (512, 1000), (135, 890)] {
            #expect(alpha(image, x, y) <= 8, "background pixel (\(x), \(y)) was kept")
        }
    }

    @Test("image-playground-extender/19#AC2 a hole behind a hard edge stays removed")
    func holeStaysRemoved() async throws {
        let result = try await remove(ring(), masker: FixedMask(mask: ringMask()))
        #expect(result.warning == nil)
        #expect(alpha(result.image, 512, 512) <= 8) // the hole
        #expect(alpha(result.image, 300, 512) >= 247) // the ring
        #expect(alpha(result.image, 5, 5) <= 8)
    }

    @Test("image-playground-extender/19#AC3 the real cyberpunk search tile keeps its corners whole (real on-device Vision)")
    func realSearchTile() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appending(path: "fixtures/cyberpunk-tile-search.png")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let raw = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let result = try await remove(raw, masker: VisionForegroundMasker())
        let image = result.image
        // Inside the tile near its lower-left and upper-right rounded corners, where Vision's mask bites in.
        for (x, y) in [(160, 790), (190, 860), (150, 760), (850, 180), (860, 200)] {
            #expect(alpha(image, x, y) >= 247, "tile pixel (\(x), \(y)) was cut away")
        }
        #expect(alpha(image, 5, 5) <= 8)
        #expect(alpha(image, 60, 820) <= 8)
    }
}
