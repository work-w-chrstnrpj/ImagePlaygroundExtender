import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Edits the selected Preset's Pack (every change is saved and validated at once), shows the validation error,
/// and runs it with `RunView` below. All logic lives in `PresetLibraryModel`.
struct PackEditorView: View {
    let model: PresetLibraryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                Form {
                    TextField("Name", text: field(\.name, default: ""))
                    LabeledContent("Style prompt") {
                        TextEditor(text: field(\.stylePrompt, default: ""))
                            .font(.body)
                            .frame(minHeight: 44, maxHeight: 80)
                    }
                    TextField("Sizes", text: sizes(forAsset: nil), prompt: Text("64, 128, 256"))
                    Toggle("Remove background", isOn: field(\.removeBackground, default: false))
                    LabeledContent("Reference image") {
                        HStack {
                            let path = model.draft?.referenceImagePath ?? ""
                            Text(path.isEmpty ? "None" : path)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(path.isEmpty ? .secondary : .primary)
                            Button("Choose…") { chooseReferenceImage() }
                            Button("Clear") { model.edit { $0.referenceImagePath = "" } }
                                .disabled(path.isEmpty)
                        }
                    }
                    Section("Assets") {
                        ForEach(model.draft?.assets ?? []) { asset in
                            HStack {
                                TextField("Name", text: assetField(asset.id, \.name), prompt: Text("name"))
                                    .frame(maxWidth: 140)
                                TextField("Prompt", text: assetField(asset.id, \.prompt), prompt: Text("prompt"))
                                TextField("Sizes", text: sizes(forAsset: asset.id), prompt: Text("Pack sizes"))
                                    .frame(maxWidth: 110)
                                Button("Remove", systemImage: "minus.circle") { model.removeAsset(id: asset.id) }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                            }
                            .labelsHidden()
                        }
                        Button("Add Asset", systemImage: "plus") { model.addAsset() }
                    }
                }
            }
            .frame(maxHeight: 360)

            if let nameWarning = model.nameWarning {
                Label(nameWarning, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
            }
            if let errorMessage = model.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            Divider()
            if let session = model.session {
                RunView(session: session, packIsValid: model.pack != nil)
            }
        }
    }

    private func field<Value>(_ keyPath: WritableKeyPath<PackDraft, Value>, default value: Value) -> Binding<Value> {
        Binding(
            get: { model.draft?[keyPath: keyPath] ?? value },
            set: { newValue in model.edit { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func assetField(_ id: UUID, _ keyPath: WritableKeyPath<AssetDraft, String>) -> Binding<String> {
        Binding(
            get: { model.draft?.assets.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { newValue in model.editAsset(id: id) { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func sizes(forAsset asset: UUID?) -> Binding<String> {
        Binding(
            get: { model.sizesText(forAsset: asset) },
            set: { model.setSizesText($0, forAsset: asset) }
        )
    }

    private func chooseReferenceImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.edit { $0.referenceImagePath = url.standardizedFileURL.path }
    }
}
