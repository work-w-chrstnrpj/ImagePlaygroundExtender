import SwiftUI

/// Root view: the Preset library, where the selected Preset's Pack is edited and run.
struct ContentView: View {
    @State private var library = PresetLibraryModel()

    var body: some View {
        PresetLibraryView(model: library)
            .frame(minWidth: 760, minHeight: 560)
    }
}
