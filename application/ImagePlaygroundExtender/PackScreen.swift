import SwiftUI
import UniformTypeIdentifiers

/// Open a Pack file and see its settings and Assets, or the validation error.
struct PackScreen: View {
    let model: PackDocumentModel
    @State private var isImporting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Open Pack…") { isImporting = true }
                .keyboardShortcut("o")

            if let errorMessage = model.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            } else if let pack = model.pack {
                PackSummary(pack: pack)
            } else {
                Text("Open a Pack JSON file to see its Assets.")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                model.load(url: url)
            case .failure:
                break // The owner cancelled or the panel failed; keep what is shown.
            }
        }
    }
}

private struct PackSummary: View {
    let pack: Pack

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(pack.name).font(.title2.bold())
            LabeledContent("Style prompt", value: pack.stylePrompt)
            LabeledContent("Sizes", value: sizesText(pack.sizes))
            LabeledContent("Remove background", value: pack.removeBackground ? "On" : "Off")
            LabeledContent("Reference image", value: pack.referenceImageURL?.lastPathComponent ?? "None")

            List(pack.assets) { asset in
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.name).font(.headline)
                    Text(asset.prompt).foregroundStyle(.secondary)
                    Text(sizesText(pack.targetSizes(for: asset)) + (asset.sizeOverride == nil ? "" : " (override)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func sizesText(_ sizes: [Int]) -> String {
        sizes.map { "\($0)px" }.joined(separator: ", ")
    }
}
