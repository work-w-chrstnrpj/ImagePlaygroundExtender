import SwiftUI

/// Ticket 02: a button that generates one image and saves it as PNG.
/// The caller picks the generator, e.g. `WalkingSkeletonView(generator: ImageCreatorGenerator())`.
struct WalkingSkeletonView: View {
    @State private var model: WalkingSkeletonModel

    init(generator: any ImageGenerating) {
        _model = State(initialValue: WalkingSkeletonModel(generator: generator))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Generate test image") {
                Task { await model.generate() }
            }
            .disabled(model.state == .generating)

            switch model.state {
            case .idle:
                Text("Saves to \(WalkingSkeletonModel.defaultOutputURL.path)")
                    .foregroundStyle(.secondary)
            case .generating:
                ProgressView("Generating…")
            case .saved(let url, let width, let height):
                Text("Saved \(width)×\(height) PNG to \(url.path)")
                    .textSelection(.enabled)
            case .failed(let error):
                Text(error.localizedDescription)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .padding()
    }
}
