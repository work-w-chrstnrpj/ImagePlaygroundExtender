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

    // Compile-and-construct check only. That the window really opens is a manual check, recorded in the ticket evidence.
    @MainActor
    @Test("image-playground-extender/01#AC1 the app scene and its root view can be built")
    func appSceneAndRootViewBuild() {
        _ = ImagePlaygroundExtenderApp().body
        _ = ContentView().body
    }

    @Test("image-playground-extender/01#AC2 the placeholder test runs hosted inside the app")
    func placeholderRunsInsideApp() {
        #expect(Bundle.main.bundleIdentifier == "local.ImagePlaygroundExtender")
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

    // Scaffold-time check that the workflow CLI is healthy. Needs Node (see AGENTS.md).
    @Test("image-playground-extender/01#AC4 the workflow validate command passes")
    func workflowValidatePasses() throws {
        var environment = ProcessInfo.processInfo.environment
        let inherited = environment["PATH"] ?? ""
        environment["PATH"] = inherited + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["node", ".ai/cli/bin/cli.mjs", "validate"]
        process.currentDirectoryURL = repoRoot
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()

        let watchdog = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: watchdog)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()

        let text = String(decoding: data, as: UTF8.self)
        #expect(process.terminationStatus == 0, "validate failed (127 means node was not found on PATH):\n\(text)")
    }
}
