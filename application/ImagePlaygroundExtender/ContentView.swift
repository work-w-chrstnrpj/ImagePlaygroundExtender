import SwiftUI

/// Root view: the Pack screen, with the ticket 02 walking-skeleton button below it.
struct ContentView: View {
    @State private var packModel = PackDocumentModel()

    var body: some View {
        VStack(spacing: 0) {
            PackScreen(model: packModel)
            Divider()
            WalkingSkeletonView(generator: ImageCreatorGenerator())
        }
        .frame(minWidth: 480, minHeight: 320)
    }
}
