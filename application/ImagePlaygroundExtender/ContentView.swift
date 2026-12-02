import Foundation
import SwiftUI

/// Root view: the Preset library, where the selected Preset's Pack is edited and run.
struct ContentView: View {
    @State private var presenter: ImagePlaygroundPresenter
    @State private var library: PresetLibraryModel
    /// Lets agents drive the app over MCP (ADR-0003); not started when the app only hosts unit tests.
    @State private var control: ControlServer?
    /// Which agents are connected and what they are doing (toolbar).
    @State private var agentStatus = AgentStatus()

    /// Generation uses the silent model when macOS allows it, otherwise Apple's Image Playground window (ADR-0002).
    init() {
        let presenter = ImagePlaygroundPresenter()
        let generator = FallbackGenerator(primary: ImageCreatorGenerator(), fallback: WindowImageGenerator.live(presenter: presenter))
        _presenter = State(initialValue: presenter)
        let library = PresetLibraryModel(store: PresetStore(folder: Self.presetsFolder), generator: generator)
        _library = State(initialValue: library)
        if !Self.isTestHost {
            let primary = ImageCreatorGenerator()
            let handler = ControlHandler(
                library: library, candidateFolder: ControlHandler.defaultCandidateFolder, presenter: presenter,
                mode: { (try? await primary.checkAvailability()) != nil ? "batch" : "image-playground-window" }
            )
            let status = AgentStatus()
            _agentStatus = State(initialValue: status)
            _control = State(initialValue: ControlServer(onEvent: { event in
                // Main queue keeps the socket's events in order.
                DispatchQueue.main.async { MainActor.assumeIsolated { status.apply(event) } }
            }) { tool, arguments in await handler.handle(tool: tool, arguments: arguments) })
        }
    }

    var body: some View {
        PresetLibraryView(model: library)
            .frame(minWidth: 760, minHeight: 560)
            .imagePlaygroundWindow(presenter)
            .toolbar {
                ToolbarItem(placement: .status) { AgentStatusView(status: agentStatus) }
            }
            .task {
                do { try control?.start() } catch {
                    FileHandle.standardError.write(Data("Agent control socket not started: \(error.localizedDescription)\n".utf8))
                }
            }
    }

    /// The real Presets folder, except when the app is only hosting unit tests: then a throwaway temp folder,
    /// so a test run never adds a starter Preset to the owner's library.
    static var presetsFolder: URL {
        guard isTestHost else { return PresetStore.defaultFolder }
        return FileManager.default.temporaryDirectory.appending(path: "ipe-test-host-presets", directoryHint: .isDirectory)
    }

    static var isTestHost: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }
}
