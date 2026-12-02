import Foundation
import SwiftUI
import Testing
@testable import ImagePlaygroundExtender

/// Repository root, derived from this file's location: tests/ImagePlaygroundExtenderTests/ScaffoldTests.swift
private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()

@Suite("image-playground-extender/01 scaffold")
struct ScaffoldTests {

    @MainActor
    @Test("image-playground-extender/01#AC1 the app has a window scene with a root view")
    func appHasWindowWithRootView() {
        _ = ImagePlaygroundExtenderApp().body
        _ = ContentView().body
    }

    @Test("image-playground-extender/01#AC2 the test target runs a placeholder test")
    func placeholderRuns() {
        #expect(String(describing: ImagePlaygroundExtenderApp.self) == "ImagePlaygroundExtenderApp")
    }

    @Test("image-playground-extender/01#AC3 AGENTS.md build and test commands match the real project and scheme")
    func agentsCommandsMatchProject() throws {
        let agents = try String(contentsOf: repoRoot.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        let build = "xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' build"
        let test = "xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test"
        #expect(agents.contains(build))
        #expect(agents.contains(test))

        let fm = FileManager.default
        #expect(fm.fileExists(atPath: repoRoot.appendingPathComponent("ImagePlaygroundExtender.xcodeproj").path))
        let scheme = "ImagePlaygroundExtender.xcodeproj/xcshareddata/xcschemes/ImagePlaygroundExtender.xcscheme"
        #expect(fm.fileExists(atPath: repoRoot.appendingPathComponent(scheme).path))
    }

    @Test("image-playground-extender/01#AC4 the workflow validate command passes")
    func workflowValidatePasses() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["node", ".ai/cli/bin/cli.mjs", "validate"]
        process.currentDirectoryURL = repoRoot
        process.environment = ProcessInfo.processInfo.environment.merging(
            ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        ) { _, new in new }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        #expect(process.terminationStatus == 0, "validate failed:\n\(text)")
    }
}
