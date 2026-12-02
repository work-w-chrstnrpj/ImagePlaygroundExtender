import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The window: Presets in the sidebar (new, duplicate, delete, import and export Pack JSON),
/// and the selected Preset's editor with its run below.
struct PresetLibraryView: View {
    let model: PresetLibraryModel
    @State private var isImporting = false
    @State private var isConfirmingDelete = false

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { model.selectedID }, set: { model.select($0) })) {
                ForEach(model.presets) { preset in
                    Text(preset.name.isEmpty ? "Untitled" : preset.name).tag(preset.id)
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 200)
            .toolbar {
                Button("New Preset", systemImage: "plus") { model.newPreset() }
                    .keyboardShortcut("n")
            }
        } detail: {
            VStack(alignment: .leading, spacing: 8) {
                if let storeError = model.storeError {
                    Label(storeError, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
                if model.draft != nil {
                    PackEditorView(model: model)
                } else {
                    ContentUnavailableView(
                        "No Preset",
                        systemImage: "square.stack",
                        description: Text("Create a Preset with + or import a Pack JSON file.")
                    )
                }
            }
            .padding()
        }
        .toolbar {
            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateSelected() }
                .disabled(model.draft == nil)
            Button("Delete", systemImage: "trash") { isConfirmingDelete = true }
                .disabled(model.draft == nil)
            Button("Import Pack JSON…", systemImage: "square.and.arrow.down") { isImporting = true }
                .keyboardShortcut("o")
            Button("Export Pack JSON…", systemImage: "square.and.arrow.up") { exportJSON() }
                .disabled(model.draft == nil)
        }
        .confirmationDialog(
            "Delete the Preset \"\(model.draft?.name ?? "")\"?",
            isPresented: $isConfirmingDelete
        ) {
            Button("Delete", role: .destructive) {
                if let id = model.selectedID { model.delete(id: id) }
            }
        } message: {
            Text("Exported images are not deleted.")
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return } // Cancelled: nothing changes.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            model.importPack(from: url)
        }
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(model.draft?.name ?? "pack").json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.exportPack(to: url)
    }
}
