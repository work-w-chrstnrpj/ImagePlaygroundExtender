import SwiftUI

/// Run a loaded Pack: Generate and Cancel, then per Asset a grid of Candidates (click to pick), progress or the error;
/// Auto-pick first, Export and Re-export from `_raw/`, and the last export's result.
struct RunView: View {
    @Bindable var session: PackSession
    /// False while the edited Pack is invalid: Generate, Export and Re-export are disabled.
    var packIsValid = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Generate") { session.start() }
                    .disabled(!packIsValid || session.isRunning)
                    .keyboardShortcut("g")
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
                            state: session.state(for: asset),
                            exporting: session.candidateToExport(for: asset),
                            pick: { session.pick($0, for: asset) }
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
    let pick: (Candidate) -> Void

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
            }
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
