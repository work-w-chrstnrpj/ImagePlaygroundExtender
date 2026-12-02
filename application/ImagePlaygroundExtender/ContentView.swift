import SwiftUI

/// Root view: the Pack screen.
struct ContentView: View {
    @State private var packModel = PackDocumentModel()

    var body: some View {
        PackScreen(model: packModel)
            .frame(minWidth: 480, minHeight: 320)
    }
}
