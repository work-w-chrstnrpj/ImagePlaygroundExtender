import SwiftUI

/// Root view: the Pack screen, where a loaded Pack is run.
struct ContentView: View {
    @State private var packModel = PackDocumentModel()

    var body: some View {
        PackScreen(model: packModel)
            .frame(minWidth: 560, minHeight: 420)
    }
}
