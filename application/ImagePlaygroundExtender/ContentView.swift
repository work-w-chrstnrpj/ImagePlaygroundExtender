import Foundation
import SwiftUI

/// Root view: the Preset library, where the selected Preset's Pack is edited and run.
struct ContentView: View {
    @State private var presenter: ImagePlaygroundPresenter
    @State private var library: PresetLibraryModel

    /// Generation uses the silent model when macOS allows it, otherwise Apple's Image Playground window (ADR-0002).
    init() {
        let presenter = ImagePlaygroundPresenter()
        let generator = FallbackGenerator(primary: ImageCreatorGenerator(), fallback: WindowImageGenerator.live(presenter: presenter))
        _presenter = State(initialValue: presenter)
        _library = State(initialValue: PresetLibraryModel(store: PresetStore(folder: Self.presetsFolder), generator: generator))
    }

    var body: some View {
        PresetLibraryView(model: library)
            .frame(minWidth: 760, minHeight: 560)
            .imagePlaygroundWindow(presenter)
    }

    /// The real Presets folder, except when the app is only hosting unit tests: then a throwaway temp folder,
    /// so a test run never adds a starter Preset to the owner's library.
    static var presetsFolder: URL {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil else { return PresetStore.defaultFolder }
        return FileManager.default.temporaryDirectory.appending(path: "ipe-test-host-presets", directoryHint: .isDirectory)
    }
}
