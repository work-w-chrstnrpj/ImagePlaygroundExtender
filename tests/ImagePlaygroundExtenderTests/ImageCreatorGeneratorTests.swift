import AppKit
import CoreGraphics
import Foundation
import ImagePlayground
import Testing
@testable import ImagePlaygroundExtender

@Suite("image-playground-extender/02 ImageCreator adapter")
struct ImageCreatorGeneratorTests {

    @Test("image-playground-extender/02#AC4 notSupported and unavailable map to the distinct unavailable error")
    func unavailableMapping() {
        #expect(ImageCreatorGenerator.map(ImageCreator.Error.notSupported) == .unavailable)
        #expect(ImageCreatorGenerator.map(ImageCreator.Error.unavailable) == .unavailable)
    }

    @Test("image-playground-extender/02#AC4 background, cancel and other errors map to their own cases")
    func otherMappings() {
        #expect(ImageCreatorGenerator.map(ImageCreator.Error.backgroundCreationForbidden) == .backgroundForbidden)
        #expect(ImageCreatorGenerator.map(ImageCreator.Error.creationCancelled) == .cancelled)
        #expect(ImageCreatorGenerator.map(CancellationError()) == .cancelled)
        if case .failed = ImageCreatorGenerator.map(ImageCreator.Error.creationFailed) {} else {
            Issue.record("creationFailed should map to .failed")
        }
        if case .failed = ImageCreatorGenerator.map(CocoaError(.fileReadUnknown)) {} else {
            Issue.record("unknown errors should map to .failed")
        }
    }
}

/// Opt-in: runs the real on-device model. Enable with `TEST_RUNNER_IPE_REAL_MODEL=1 xcodebuild ... test`.
@Suite(
    "image-playground-extender/02 real model (opt-in)",
    .enabled(if: ProcessInfo.processInfo.environment["IPE_REAL_MODEL"] == "1")
)
struct RealModelTests {

    @Test("image-playground-extender/02#AC3 the real adapter generates one valid, non-empty image", .timeLimit(.minutes(3)))
    func realGeneration() async throws {
        print("IPE finding: availableStyles = \(await ImageCreatorGenerator.availableStyleIDs())")
        print("IPE finding: app is active (frontmost) = \(await NSApplication.shared.isActive)")
        do {
            _ = try await ImageCreator()
        } catch {
            print("IPE finding: raw ImageCreator() error = \(error) / \(error as NSError)")
        }

        let request = GenerationRequest(prompts: ["a neon cyberpunk cat icon"], style: .illustration, count: 1)
        let started = Date()
        let images: [CGImage]
        do {
            images = try await ImageCreatorGenerator().generate(request)
        } catch {
            print("IPE finding: generation failed with \(error)")
            throw error
        }
        print("IPE finding: \(images.count) image(s) in \(Date().timeIntervalSince(started))s")

        let image = try #require(images.first)
        print("IPE finding: raw size = \(image.width)x\(image.height), alphaInfo = \(image.alphaInfo.rawValue)")
        #expect(image.width > 0)
        #expect(image.height > 0)

        let output = FileManager.default.temporaryDirectory.appendingPathComponent("ipe-real-model.png")
        try PNGWriter.write(image, to: output)
        print("IPE finding: wrote \(output.path)")
        #expect(FileManager.default.fileExists(atPath: output.path))
    }
}
