import SwiftUI

/// Run a loaded Pack: Generate and Cancel, then per Asset a grid of Candidates, progress or the error.
struct RunView: View {
    let session: PackSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Generate") { session.start() }
                    .disabled(session.isRunning)
                    .keyboardShortcut("g")
                Button("Cancel") { session.cancel() }
                    .disabled(!session.isRunning)
                    .keyboardShortcut(".")
            }
            if let message = session.message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(session.pack.assets) { asset in
                        AssetRunRow(
                            asset: asset,
                            sizes: session.pack.targetSizes(for: asset),
                            state: session.state(for: asset)
                        )
                    }
                }
            }
        }
    }
}

private struct AssetRunRow: View {
    let asset: Asset
    let sizes: [Int]
    let state: AssetRunState

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 160), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(asset.name).font(.headline)
            Text(asset.prompt).foregroundStyle(.secondary)
            Text(sizes.map { "\($0)px" }.joined(separator: ", ") + (asset.sizeOverride == nil ? "" : " (override)"))
                .font(.caption)
                .foregroundStyle(.secondary)
            switch state {
            case .pending:
                EmptyView()
            case .generating:
                ProgressView().controlSize(.small)
            case .done(let candidates):
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(candidates) { candidate in
                        Image(decorative: candidate.image, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            case .failed(let message):
                Text(message)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            case .cancelled:
                Text("Cancelled").foregroundStyle(.secondary)
            }
        }
    }
}
