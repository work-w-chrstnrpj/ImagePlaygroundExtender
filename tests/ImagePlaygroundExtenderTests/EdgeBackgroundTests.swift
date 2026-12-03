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

/// Like the plush icons: a yellow rounded tile filling most of a light background, with a white disc (the symbol) on it.
/// `margin` is the light border around the tile, in pixels.
private func tile(size: Int = 1024, margin: Int = 60) -> CGImage {
    let context = rgbContext(size)
    context.setFillColor(red: 0.97, green: 0.97, blue: 0.97, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setFillColor(red: 1, green: 0.75, blue: 0.1, alpha: 1)
    let rect = CGRect(x: margin, y: margin, width: size - 2 * margin, height: size - 2 * margin)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: CGFloat(size) * 0.18, cornerHeight: CGFloat(size) * 0.18, transform: nil))
    context.fillPath()
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fillEllipse(in: CGRect(x: size * 3 / 8, y: size * 3 / 8, width: size / 4, height: size / 4))
    return context.makeImage()!
}

/// A red disc on a light grey background with a soft grey shadow below it: a subject on a plain background.
private func subjectWithShadow(size: Int = 1024) -> CGImage {
    let context = rgbContext(size)
    context.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setShadow(offset: CGSize(width: 0, height: -20), blur: 40, color: CGColor(gray: 0, alpha: 0.35))
    context.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
    context.fillEllipse(in: CGRect(x: size / 4, y: size / 4, width: size / 2, height: size / 2))
    return context.makeImage()!
}

/// A 1-pixel black and white checkerboard: no plain background anywhere.
private func checkerboard(size: Int = 512) -> CGImage {
    let context = rgbContext(size)
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
    for y in 0..<size { for x in stride(from: y % 2, to: size, by: 2) { context.fill(CGRect(x: x, y: y, width: 1, height: 1)) } }
    return context.makeImage()!
}

/// A white disc of `fraction` of the image's width on black, in the grey format a foreground mask uses.
private func discMask(size: Int, fraction: CGFloat) -> CGImage {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
    )!
    context.setFillColor(gray: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setFillColor(gray: 1, alpha: 1)
    let disc = CGFloat(size) * fraction
    context.fillEllipse(in: CGRect(x: (CGFloat(size) - disc) / 2, y: (CGFloat(size) - disc) / 2, width: disc, height: disc))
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

private func remove(_ image: CGImage, mask: CGImage?) async throws -> ProcessedRaw {
    let pack = Pack(
        name: "icons", stylePrompt: "plush", referenceImageURL: nil, sizes: [64], removeBackground: true,
        assets: [Asset(name: "today", prompt: "a sunrise", sizeOverride: nil)], id: UUID()
    )
    return try await BackgroundRemover(masker: FixedMask(mask: mask)).process(image, asset: pack.assets[0], pack: pack)
}

@Suite("image-playground-extender/15 background removal keeps tile icons whole")
struct EdgeBackgroundTests {

    @Test("image-playground-extender/15#AC1 a mask that keeps only the symbol on a tile is not used: the whole tile stays and only the plain edge background is cleared, with a warning")
    func tileKeptWhole() async throws {
        let raw = tile()
        let result = try await remove(raw, mask: discMask(size: 1024, fraction: 0.25)) // Vision-like: the white symbol only
        #expect(result.warning == BackgroundRemover.cutIntoSubjectWarning)
        let image = result.image
        #expect(image.width == 1024 && image.height == 1024)
        #expect(alpha(image, 512, 512) >= 247) // the symbol
        #expect(alpha(image, 200, 512) >= 247) // the yellow tile beside it
        #expect(alpha(image, 512, 120) >= 247) // the tile near its top edge
        #expect(alpha(image, 5, 5) <= 8) // the plain background outside the tile
        #expect(alpha(image, 1018, 1018) <= 8)
        #expect(alpha(image, 30, 512) <= 8)
    }

    @Test("image-playground-extender/15#AC1 the edge fill clears the plain border and stops at the tile")
    func edgeFill() throws {
        let edge = try EdgeBackground(of: tile(size: 512, margin: 40))
        #expect(edge.width == 512)
        #expect(edge.cleared[0])
        #expect(edge.cleared[256 * 512 + 10]) // left border
        #expect(!edge.cleared[256 * 512 + 100]) // inside the tile
        #expect(!edge.cleared[256 * 512 + 256]) // the symbol
        #expect(edge.clearedShare > 0.1 && edge.clearedShare < 0.4)
    }

    @Test("image-playground-extender/15#AC1 large images are analysed at a reduced size and the mask still fits the full image")
    func reducedSize() async throws {
        let edge = try EdgeBackground(of: tile(size: 2048, margin: 120))
        #expect(max(edge.width, edge.height) == EdgeBackground.analysisSize)
        let result = try await remove(tile(size: 2048, margin: 120), mask: discMask(size: 512, fraction: 0.25))
        #expect(result.image.width == 2048)
        #expect(alpha(result.image, 400, 1024) >= 247)
        #expect(alpha(result.image, 10, 10) <= 8)
    }

    @Test("image-playground-extender/15#AC2 with no plain edge background to clear, the image keeps its background with a warning")
    func nothingToClear() async throws {
        let result = try await remove(checkerboard(), mask: discMask(size: 512, fraction: 0.2))
        #expect(result.warning == BackgroundRemover.cutIntoSubjectKeptWarning)
        #expect([.none, .noneSkipFirst, .noneSkipLast].contains(result.image.alphaInfo))
    }

    @Test("image-playground-extender/15#AC3 a mask that removes only the plain background is used as before, with no warning")
    func plainBackgroundUnchanged() async throws {
        let raw = subjectWithShadow()
        let mask = discMask(size: 1024, fraction: 0.5)
        let result = try await remove(raw, mask: mask)
        #expect(result.warning == nil)
        let expected = try BackgroundRemover.applying(mask, to: raw)
        for (x, y) in [(5, 5), (512, 512), (512, 900), (300, 300)] {
            #expect(alpha(result.image, x, y) == alpha(expected, x, y))
        }
    }

    @Test("image-playground-extender/15#AC4 a real plush tile from the owner's run keeps its whole fur cushion (real on-device Vision)")
    func realPlushTile() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appending(path: "fixtures/plush-tile-today.png")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let raw = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let pack = Pack(
            name: "plush", stylePrompt: "plush", referenceImageURL: nil, sizes: [64], removeBackground: true,
            assets: [Asset(name: "today", prompt: "a sunrise", sizeOverride: nil)], id: UUID()
        )
        let result = try await BackgroundRemover().process(raw, asset: pack.assets[0], pack: pack)
        let image = result.image
        let w = image.width
        // The yellow fur beside the sun and below the horizon, well inside the cushion, must survive.
        for (x, y) in [(w * 18 / 100, w / 2), (w / 2, w * 80 / 100), (w * 82 / 100, w * 30 / 100), (w / 2, w / 2)] {
            #expect(alpha(image, x, y) >= 247, "cushion pixel (\(x), \(y)) was cut away")
        }
        #expect(alpha(image, 2, 2) <= 8, "the corner outside the cushion should be transparent")
    }

    @Test("image-playground-extender/15#AC3 no foreground found still keeps the background with the usual warning (06#AC4)")
    func noForegroundUnchanged() async throws {
        let result = try await remove(tile(), mask: nil)
        #expect(result.warning == BackgroundRemover.noForegroundWarning)
    }
}
