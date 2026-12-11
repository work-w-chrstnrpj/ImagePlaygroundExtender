import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Run a loaded Pack: Generate and Cancel, then per Asset a grid of Candidates (click to pick), progress or the error;
/// Auto-pick first, Export and Re-export from `_raw/`, and the last export's result.
struct RunView: View {
    @Bindable var session: PackSession
    /// False while the edited Pack is invalid: Generate, Export and Re-export are disabled.
    var packIsValid = true

    /// "Generate", or "Generate 2 missing" when the next run makes only some of the Assets (ticket 14).
    var generateTitle: String {
        let count = session.assetsToGenerate.count
        if session.isRunning || count == session.pack.assets.count { return "Generate" }
        return count == 0 ? "All marked generated" : "Generate \(count) missing"
    }

    /// What the last "Add images…" did, shown under the buttons until the next one.
    @State private var addResult: PackSession.AddImagesResult?

    private func addImages() {
        let panel = NSOpenPanel()
        panel.title = "Add images"
        panel.message = "Choose image files, or a folder, named after the Assets (home.png, home-256.png)."
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.png, .jpeg, .heic, .folder]
        guard panel.runModal() == .OK else { return }
        addResult = session.addImages(from: panel.urls)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(generateTitle) { session.start() }
                    .disabled(!packIsValid || session.isRunning)
                    .keyboardShortcut("g")
                    .help("Makes images for the Assets that have none yet; when every Asset has images, makes them all again.")
                Button("Regenerate all") { session.start(all: true) }
                    .disabled(!packIsValid || session.isRunning || !session.hasCandidates)
                    .help("Makes new images for every Asset, replacing the ones it has.")
                Button("Add images…") { addImages() }
                    .disabled(session.isRunning)
                    .help("Adds images made earlier to the Assets they are named after (home.png, or home-256.png from an export), and marks those Assets as generated.")
                Button("Cancel") { session.cancel() }
                    .disabled(!session.isRunning)
                    .keyboardShortcut(".")
                Divider().frame(height: 16)
                Toggle("Auto-pick first", isOn: $session.autoPickFirst)
                Button("Export") { Task { await session.export() } }
                    .disabled(!packIsValid || session.isRunning || session.isExporting)
                    .keyboardShortcut("e")
                Button("Re-export from _raw") { Task { await session.reexport() } }
                    .disabled(!packIsValid || session.isExporting)
                if session.isExporting { ProgressView().controlSize(.small) }
            }
            Text("Output: \(PackExporter.folder(for: session.pack, in: session.outputRoot).path)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if let exportError = session.exportError {
                Label(exportError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            if let result = session.exportResult {
                ExportResultView(result: result)
            }
            if let addResult {
                Text("Added \(addResult.added.count) image(s)"
                    + (addResult.notAdded.isEmpty ? "." : "; not added: \(addResult.notAdded.joined(separator: ", ")).")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            if let message = session.message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            if !session.queue.isEmpty {
                QueueView(queue: session.queue)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(session.pack.assets) { asset in
                        AssetRunRow(
                            asset: asset,
                            sizes: session.pack.targetSizes(for: asset),
                            state: session.state(for: asset),
                            exporting: session.candidateToExport(for: asset),
                            generatingMore: session.generatingMore == asset.id,
                            canGenerateMore: packIsValid && session.canGenerateMore(for: asset),
                            checked: session.isChecked(asset),
                            setChecked: { session.setChecked($0, for: asset) },
                            pick: { session.pick($0, for: asset) },
                            generateMore: { session.startGeneratingMore(for: asset) }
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
    /// The Candidate export will use (picked, or first with auto-pick); highlighted.
    let exporting: Candidate?
    let generatingMore: Bool
    let canGenerateMore: Bool
    /// Generate leaves this Asset alone (ticket 17); automatic when it has images, or set by the owner.
    let checked: Bool
    let setChecked: (Bool) -> Void
    let pick: (Candidate) -> Void
    let generateMore: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 160), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button { setChecked(!checked) } label: {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(checked ? Color.green : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(checked ? "Marked generated: Generate skips this Asset. Click to make it again next time." : "Not generated: Generate makes this Asset. Click to mark it generated and skip it.")
                .accessibilityLabel(checked ? "\(asset.name) is marked generated" : "\(asset.name) is not marked generated")
                .accessibilityAddTraits(.isToggle)
                Text(asset.name).font(.headline)
                if generatingMore {
                    ProgressView().controlSize(.small)
                } else if canGenerateMore {
                    Button("Generate another", action: generateMore)
                        .controlSize(.small)
                }
            }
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
                            .overlay {
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.accentColor, lineWidth: candidate == exporting ? 3 : 0)
                            }
                            .onTapGesture { pick(candidate) }
                            .accessibilityAddTraits(candidate == exporting ? [.isButton, .isSelected] : .isButton)
                    }
                }
            case .failed(let message):
                Text(message)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            case .cancelled:
                Text("Cancelled").foregroundStyle(.secondary)
            case .skipped:
                Text("Skipped (Image Playground window closed)").foregroundStyle(.secondary)
            }
        }
    }
}

/// The Assets still to generate in this run; each leaves the list once it finishes (ticket 09).
private struct QueueView: View {
    let queue: [Asset]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Still to generate (\(queue.count)): \(queue.map(\.name).joined(separator: ", "))")
                .font(.callout)
            Text("If Image Playground opens, click an image to accept it for the Asset named in the prompt; Cancel in that window skips the Asset.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Where the export went, how many files were written, oversize sizes skipped, warnings and per-Asset errors.
private struct ExportResultView: View {
    let result: PackExportResult

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Wrote \(result.written.count) files to \(result.folder.path)")
                .textSelection(.enabled)
            if !result.skipped.isEmpty {
                Text("Skipped (no pick): \(result.skipped.joined(separator: ", "))").foregroundStyle(.secondary)
            }
            ForEach(Array(result.oversize.enumerated()), id: \.offset) { _, flag in
                Label(
                    "\(flag.asset): \(flag.size)px is larger than the Raw image (\(flag.rawWidth)x\(flag.rawHeight)); not exported",
                    systemImage: "exclamationmark.triangle"
                ).foregroundStyle(.orange)
            }
            ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warning in
                Label("\(warning.asset): \(warning.message)", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            ForEach(Array(result.failures.enumerated()), id: \.offset) { _, failure in
                Label("\(failure.asset): \(failure.message)", systemImage: "xmark.octagon").foregroundStyle(.red)
            }
        }
        .font(.callout)
    }
}
