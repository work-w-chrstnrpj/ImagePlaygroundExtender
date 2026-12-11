import Foundation

/// Carries out agent tool calls on the same model the window uses (ADR-0003). Every call either changes what it says
/// or nothing: arguments and Packs are checked before anything is touched. Images only ever come from the session's
/// own generator (Extender's Image Playground window); no tool takes image data.
@MainActor
final class ControlHandler {
    private let library: PresetLibraryModel
    /// Where Candidate images are written as PNG files so the agent can open them.
    private let candidateFolder: URL
    /// The Image Playground window bridge, for accept_image, skip_asset and the window's status. Nil in batch-only setups.
    private let presenter: ImagePlaygroundPresenter?
    /// "batch" when the silent model is usable, "image-playground-window" otherwise.
    private let mode: @MainActor () async -> String
    /// The queue of Assets the daily limit stopped (ticket 18); nil when there is none to report.
    private let resume: ResumeController?
    /// Runs started by a tool that may not have set `isRunning` yet.
    private var workInFlight = 0

    init(
        library: PresetLibraryModel,
        candidateFolder: URL,
        presenter: ImagePlaygroundPresenter? = nil,
        mode: @escaping @MainActor () async -> String = { "unknown" },
        resume: ResumeController? = nil
    ) {
        self.resume = resume
        self.library = library
        self.candidateFolder = candidateFolder
        self.presenter = presenter
        self.mode = mode
    }

    static var defaultCandidateFolder: URL {
        FileManager.default.temporaryDirectory.appending(path: "ImagePlaygroundExtender-Candidates", directoryHint: .isDirectory)
    }

    private struct Failure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    func handle(tool: String, arguments: JSONValue) async -> ControlReply {
        do {
            let arguments = arguments == .null ? .object([:]) : arguments
            guard case .object = arguments else { throw Failure("Arguments must be a JSON object.") }
            return .ok(try await run(tool, arguments))
        } catch let failure as Failure {
            return .failure(failure.message)
        } catch let error as PackError {
            return .failure(error.message)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func run(_ tool: String, _ arguments: JSONValue) async throws -> JSONValue {
        switch tool {
        case "get_pack_format": return .object(["format": .string(ControlTools.packFormat)])
        case "list_presets": return listPresets()
        case "get_preset": return try getPreset(arguments)
        case "create_preset": return try createPreset(arguments)
        case "update_preset": return try updatePreset(arguments)
        case "select_preset":
            library.select(try existingPreset(arguments).id)
            return .object(["selected": .string(library.selectedID?.uuidString ?? "")])
        case "delete_preset": return try deletePreset(arguments)
        case "duplicate_preset": return try duplicatePreset(arguments)
        case "import_pack_file": return try importPackFile(arguments)
        case "export_pack_file": return try exportPackFile(arguments)
        case "edit_preset": return try editPreset(arguments)
        case "accept_image": return try acceptImage()
        case "skip_asset": return try skipAsset()
        case "generate": return try await generate(arguments)
        case "get_run_status": return try await runStatus(arguments)
        case "cancel_run":
            try session().cancel()
            return .object(["cancelled": .bool(true)])
        case "generate_another": return try await generateAnother(arguments)
        case "pick_candidate": return try pick(arguments)
        case "set_generated_mark": return try setGeneratedMark(arguments)
        case "add_images": return try addImages(arguments)
        case "resume_queue": return try resumeQueue(arguments)
        case "export": return try await export(arguments, again: false)
        case "reexport": return try await export(arguments, again: true)
        default: throw Failure("Unknown tool \(tool)")
        }
    }

    // MARK: Presets

    private func listPresets() -> JSONValue {
        .object(["presets": .array(library.presets.map { draft in
            var entry: [String: JSONValue] = [
                "id": .string(draft.id.uuidString),
                "name": .string(draft.name),
                "selected": .bool(draft.id == library.selectedID),
            ]
            do throws(PackError) {
                _ = try PackValidator.validate(draft)
                entry["valid"] = .bool(true)
            } catch {
                entry["valid"] = .bool(false)
                entry["problem"] = .string(error.message)
            }
            return .object(entry)
        })])
    }

    private func getPreset(_ arguments: JSONValue) throws -> JSONValue {
        let draft = try existingPreset(arguments)
        var result: [String: JSONValue] = ["id": .string(draft.id.uuidString), "pack": JSONValue.from(try draft.jsonData()) ?? .null]
        do throws(PackError) { _ = try PackValidator.validate(draft) } catch { result["problem"] = .string(error.message) }
        return .object(result)
    }

    private func createPreset(_ arguments: JSONValue) throws -> JSONValue {
        var draft = try validDraft(arguments)
        draft.id = UUID()
        guard let saved = library.importDraft(draft) else { throw Failure(library.storeError ?? "The Preset could not be saved.") }
        return presetSummary(saved)
    }

    private func updatePreset(_ arguments: JSONValue) throws -> JSONValue {
        let existing = try existingPreset(arguments)
        let draft = try validDraft(arguments)
        library.select(existing.id)
        library.replaceSelected(with: draft)
        if let problem = library.storeError { throw Failure(problem) }
        return presetSummary(library.draft ?? draft)
    }

    private func deletePreset(_ arguments: JSONValue) throws -> JSONValue {
        let draft = try existingPreset(arguments)
        library.delete(id: draft.id)
        if let problem = library.storeError { throw Failure(problem) }
        return .object(["deleted": .string(draft.id.uuidString)])
    }

    private func duplicatePreset(_ arguments: JSONValue) throws -> JSONValue {
        let original = try existingPreset(arguments)
        library.select(original.id)
        library.duplicateSelected()
        if let problem = library.storeError { throw Failure(problem) }
        guard let copy = library.draft, copy.id != original.id else { throw Failure("The Preset could not be duplicated.") }
        return presetSummary(copy)
    }

    private func importPackFile(_ arguments: JSONValue) throws -> JSONValue {
        let url = try absoluteFile(arguments["path"])
        let before = Set(library.presets.map(\.id))
        library.importPack(from: url)
        if let problem = library.storeError { throw Failure(problem) }
        guard let draft = library.draft, !before.contains(draft.id) else { throw Failure("Nothing was imported.") }
        return presetSummary(draft)
    }

    private func exportPackFile(_ arguments: JSONValue) throws -> JSONValue {
        let draft = try existingPreset(arguments)
        let url = try absoluteFile(arguments["path"])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        library.exportPack(id: draft.id, to: url)
        if let problem = library.storeError { throw Failure(problem) }
        return .object(["path": .string(url.path)])
    }

    private func absoluteFile(_ value: JSONValue?) throws -> URL {
        guard let text = value?.stringValue, !text.isEmpty else { throw Failure("path is required (an absolute file path).") }
        let expanded = (text as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { throw Failure("path must be an absolute file path, like /Users/you/Desktop/pack.json.") }
        return URL(fileURLWithPath: expanded)
    }

    /// Changes only what is sent: Pack fields in `fields`, and/or one Asset by name in `asset` (add when the name is
    /// new, change prompt/sizes/newName, or `remove`). The result is validated like a whole Pack; invalid changes nothing.
    private func editPreset(_ arguments: JSONValue) throws -> JSONValue {
        let existing = try existingPreset(arguments)
        guard var pack = JSONValue.from(try existing.jsonData()) else { throw Failure("The Preset could not be read.") }
        if let fields = arguments["fields"] {
            guard case .object(let values) = fields else { throw Failure("fields must be an object of Pack fields.") }
            for (key, value) in values {
                guard ["name", "stylePrompt", "sizes", "removeBackground", "referenceImage"].contains(key) else {
                    throw Failure("fields can set name, stylePrompt, sizes, removeBackground or referenceImage; use asset for Assets.")
                }
                pack[key] = value
            }
        }
        if let change = arguments["asset"] {
            pack["assets"] = .array(try applyAssetChange(change, to: pack["assets"]?.arrayValue ?? []))
        }
        guard arguments["fields"] != nil || arguments["asset"] != nil else { throw Failure("Send fields and/or asset to change.") }
        return try updatePreset(.object(["id": .string(existing.id.uuidString), "pack": pack]))
    }

    private func applyAssetChange(_ change: JSONValue, to assets: [JSONValue]) throws -> [JSONValue] {
        guard case .object = change, let name = change["name"]?.stringValue else { throw Failure("asset needs a name.") }
        var assets = assets
        let index = assets.firstIndex { $0["name"]?.stringValue?.caseInsensitiveCompare(name) == .orderedSame }
        if change["remove"]?.boolValue == true {
            guard let index else { throw Failure("No Asset named \(name) to remove.") }
            assets.remove(at: index)
            return assets
        }
        guard let index else {
            guard let prompt = change["prompt"]?.stringValue else { throw Failure("A new Asset needs a prompt.") }
            var added: JSONValue = .object(["name": .string(name), "prompt": .string(prompt)])
            if let sizes = change["sizes"], sizes != .null { added["sizes"] = sizes }
            assets.append(added)
            return assets
        }
        var asset = assets[index]
        if let prompt = change["prompt"] { asset["prompt"] = prompt }
        if let newName = change["newName"] { asset["name"] = newName }
        if let sizes = change["sizes"] { asset["sizes"] = sizes == .null ? nil : sizes }
        assets[index] = asset
        return assets
    }

    private func presetSummary(_ draft: PackDraft) -> JSONValue {
        var result: [String: JSONValue] = ["id": .string(draft.id.uuidString), "name": .string(draft.name)]
        if let warning = library.nameWarning { result["warning"] = .string(warning) }
        return .object(result)
    }

    /// The Pack in `arguments["pack"]`, read and validated exactly like a Pack file. Relative reference image paths
    /// resolve against the home folder.
    private func validDraft(_ arguments: JSONValue) throws -> PackDraft {
        guard let pack = arguments["pack"], case .object = pack else { throw Failure("pack must be a Pack JSON object (see get_pack_format).") }
        let data = try JSONEncoder().encode(pack)
        let draft = try PackLoader.draft(from: data, fallbackName: "Agent Pack", folder: FileManager.default.homeDirectoryForCurrentUser)
        _ = try PackValidator.validate(draft)
        return draft
    }

    private func existingPreset(_ arguments: JSONValue) throws -> PackDraft {
        guard let text = arguments["id"]?.stringValue else { throw Failure("id is required (a Preset id from list_presets).") }
        guard let id = UUID(uuidString: text) else { throw Failure("id must be a Preset id (UUID) from list_presets.") }
        guard let draft = library.presets.first(where: { $0.id == id }) else { throw Failure("No Preset with id \(text). Call list_presets.") }
        return draft
    }

    // MARK: Runs

    private func session() throws -> PackSession {
        guard library.draft != nil else { throw Failure("No Preset is selected. Call list_presets and select_preset.") }
        guard let session = library.session, library.pack != nil else {
            throw Failure(library.errorMessage ?? "The selected Preset is not valid.")
        }
        return session
    }

    private func generate(_ arguments: JSONValue) async throws -> JSONValue {
        if arguments["id"] != nil { library.select(try existingPreset(arguments).id) }
        let session = try session()
        guard !session.isRunning, workInFlight == 0 else { throw Failure("A run is already going. Call get_run_status or cancel_run.") }
        let autoAccept = arguments["autoAccept"]?.boolValue ?? false
        let all = arguments["all"]?.boolValue ?? false
        let assets = all ? session.pack.assets : session.assetsToGenerate
        guard !assets.isEmpty else {
            throw Failure("Every Asset is marked generated, so there is nothing to make. Call set_generated_mark with checked false for the Assets to remake, or generate with all true to remake every Asset.")
        }
        track { await session.run(autoAccept: autoAccept, all: all) }
        return .object([
            "started": .bool(true),
            "autoAccept": .bool(autoAccept),
            "assets": .array(assets.map { .string($0.name) }),
            "note": .string(autoAccept
                ? "Extender accepts each Image Playground image itself. Call get_run_status with waitSeconds until running is false."
                : "Image Playground opens in Extender for each Asset; the owner accepts each image (Done), or call accept_image. Then call get_run_status with waitSeconds."),
        ])
    }

    private func acceptImage() throws -> JSONValue {
        guard let presenter, presenter.current != nil else { throw Failure("No Image Playground window is open. Call generate or generate_another first.") }
        switch presenter.accept() {
        case .pressed: return .object(["accepted": .bool(true)])
        case .notReady: throw Failure("The image is not ready yet (Done is disabled). Try again in a few seconds.")
        case .notFound: throw Failure("Extender could not find Image Playground's Done button; the owner has to click it.")
        case .noWindow: throw Failure("No Image Playground window is open. Call generate or generate_another first.")
        }
    }

    private func skipAsset() throws -> JSONValue {
        guard let presenter, let current = presenter.current else { throw Failure("No Image Playground window is open. Call generate or generate_another first.") }
        presenter.skip()
        return .object(["skipped": .string(current.generation.prompts.last ?? "")])
    }

    private func generateAnother(_ arguments: JSONValue) async throws -> JSONValue {
        let session = try session()
        let asset = try asset(named: arguments["asset"], in: session)
        if workInFlight == 0, !session.isRunning, session.state(for: asset) == .pending {
            throw Failure("\(asset.name) has no images yet. Call generate: it makes images only for the Assets that have none and keeps the others.")
        }
        guard workInFlight == 0, session.canGenerateMore(for: asset) else {
            throw Failure("Can't generate another for \(asset.name) now: a run is going or the Asset has not finished.")
        }
        let autoAccept = arguments["autoAccept"]?.boolValue ?? false
        track { await session.generateMore(for: asset, autoAccept: autoAccept) }
        return .object(["started": .bool(true)])
    }

    /// Turns an Asset's "generated" check mark on or off (ticket 17): Generate skips checked Assets.
    private func setGeneratedMark(_ arguments: JSONValue) throws -> JSONValue {
        let session = try session()
        let asset = try asset(named: arguments["asset"], in: session)
        guard let checked = arguments["checked"]?.boolValue else { throw Failure("checked is required (true or false).") }
        session.setChecked(checked, for: asset)
        return .object(["asset": .string(asset.name), "checked": .bool(session.isChecked(asset))])
    }

    /// Adds image files, or folders of them, to the Assets they are named after (ticket 17).
    private func addImages(_ arguments: JSONValue) throws -> JSONValue {
        let session = try session()
        guard workInFlight == 0, !session.isRunning else { throw Failure("Wait for the run to finish (get_run_status) before adding images.") }
        guard case .array(let items)? = arguments["paths"], !items.isEmpty else {
            throw Failure("paths is required: a list of absolute paths of image files or folders.")
        }
        let urls = try items.map { item -> URL in
            guard let path = item.stringValue, path.hasPrefix("/") else { throw Failure("Every path must be absolute.") }
            guard FileManager.default.fileExists(atPath: path) else { throw Failure("No file or folder at \(path).") }
            return URL(fileURLWithPath: path)
        }
        let result = session.addImages(from: urls)
        return .object([
            "added": .array(result.added.map(JSONValue.string)),
            "notAdded": .array(result.notAdded.map(JSONValue.string)),
        ])
    }

    /// Tries a queue the daily limit stopped now (ticket 18#AC7): the given Preset's, else the first.
    private func resumeQueue(_ arguments: JSONValue) throws -> JSONValue {
        guard let resume else { throw Failure("Resuming is not available here.") }
        let wanted = arguments["id"]?.stringValue.flatMap(UUID.init(uuidString:))
        guard let queue = resume.queues.first(where: { wanted == nil || $0.presetID == wanted }) else {
            throw Failure("No queue to resume: no run has stopped at Apple's daily limit.")
        }
        guard library.session?.isRunning != true, workInFlight == 0 else { throw Failure("A run is already going. Call get_run_status or cancel_run.") }
        track { await resume.resumeNow(presetID: queue.presetID) }
        return .object([
            "started": .bool(true),
            "preset": .string(queue.presetName),
            "assets": .array(queue.assets.map(JSONValue.string)),
            "note": .string("Extender accepts each image itself. If Apple's limit is still reached the queue stays with a later next try. Call get_run_status with waitSeconds."),
        ])
    }

    private func queueStatus() -> JSONValue {
        guard let resume else { return .array([]) }
        return .array(resume.queues.map { queue in
            .object([
                "preset": .string(queue.presetName),
                "id": .string(queue.presetID.uuidString),
                "assetsLeft": .array(queue.assets.map(JSONValue.string)),
                "nextTry": .string(queue.nextTry.ISO8601Format()),
                "paused": .bool(queue.paused),
                "summary": .string(resume.summary(of: queue)),
            ])
        })
    }

    private func track(_ work: @escaping @MainActor () async -> Void) {
        workInFlight += 1
        Task { @MainActor in
            await work()
            workInFlight -= 1
        }
    }

    private func pick(_ arguments: JSONValue) throws -> JSONValue {
        let session = try session()
        let asset = try asset(named: arguments["asset"], in: session)
        guard let text = arguments["candidate"]?.stringValue,
              let candidate = session.candidates(for: asset).first(where: { $0.id.uuidString == text.uppercased() }) else {
            throw Failure("No Candidate \(arguments["candidate"]?.stringValue ?? "(missing)") for \(asset.name). Call get_run_status.")
        }
        session.pick(candidate, for: asset)
        return .object(["picked": .string(candidate.id.uuidString), "asset": .string(asset.name)])
    }

    private func asset(named value: JSONValue?, in session: PackSession) throws -> Asset {
        guard let name = value?.stringValue else { throw Failure("asset is required (an Asset name).") }
        guard let asset = session.pack.assets.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw Failure("No Asset named \(name) in \(session.pack.name).")
        }
        return asset
    }

    private func runStatus(_ arguments: JSONValue) async throws -> JSONValue {
        let session = try session()
        let wait = min(max(arguments["waitSeconds"]?.numberValue ?? 0, 0), 50)
        let deadline = ContinuousClock.now + .seconds(wait)
        while (session.isRunning || workInFlight > 0), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(200))
        }
        let pack = session.pack
        var window: JSONValue = .null
        if let presenter, let current = presenter.current {
            window = .object([
                "asset": .string(current.generation.prompts.last ?? ""),
                "autoAccept": .bool(current.generation.autoAccept),
                "note": presenter.note.map(JSONValue.string) ?? .null,
            ])
        }
        return .object([
            "preset": .string(pack.name),
            "id": .string(pack.id.uuidString),
            "mode": .string(await mode()),
            "outputFolder": .string(PackExporter.folder(for: pack, in: session.outputRoot).path),
            "nameWarning": library.nameWarning.map(JSONValue.string) ?? .null,
            "window": window,
            "running": .bool(session.isRunning || workInFlight > 0),
            "queue": .array(session.queue.map { .string($0.name) }),
            "message": session.message.map(JSONValue.string) ?? .null,
            "autoPickFirst": .bool(session.autoPickFirst),
            "resumeQueue": queueStatus(),
            "retryMinutes": resume.map { .number(Double($0.retryMinutes)) } ?? .null,
            "assets": .array(pack.assets.map { assetStatus($0, in: session) }),
        ])
    }

    private func assetStatus(_ asset: Asset, in session: PackSession) -> JSONValue {
        let state = session.state(for: asset)
        var entry: [String: JSONValue] = ["name": .string(asset.name), "prompt": .string(asset.prompt)]
        switch state {
        case .pending: entry["state"] = .string("pending")
        case .generating: entry["state"] = .string("generating")
        case .done: entry["state"] = .string("done")
        case .failed(let message):
            entry["state"] = .string("failed")
            entry["error"] = .string(message)
        case .cancelled: entry["state"] = .string("cancelled")
        case .skipped: entry["state"] = .string("skipped")
        }
        entry["checked"] = .bool(session.isChecked(asset))
        if session.generatingMore == asset.id { entry["generatingAnother"] = .bool(true) }
        let picked = session.selectedCandidate(for: asset)?.id
        entry["candidates"] = .array(session.candidates(for: asset).map { candidate in
            var item: [String: JSONValue] = [
                "id": .string(candidate.id.uuidString),
                "width": .number(Double(candidate.image.width)),
                "height": .number(Double(candidate.image.height)),
                "picked": .bool(candidate.id == picked),
            ]
            if let path = candidateFile(candidate) { item["path"] = .string(path) }
            return .object(item)
        })
        return .object(entry)
    }

    /// The Candidate as a PNG file, written once.
    private func candidateFile(_ candidate: Candidate) -> String? {
        let url = candidateFolder.appending(path: "\(candidate.id.uuidString).png")
        if !FileManager.default.fileExists(atPath: url.path) {
            do { try PNGWriter.write(candidate.image, to: url) } catch { return nil }
        }
        return url.path
    }

    // MARK: Export

    private func export(_ arguments: JSONValue, again: Bool) async throws -> JSONValue {
        let session = try session()
        guard !session.isRunning, workInFlight == 0 else { throw Failure("Wait for the run to finish (get_run_status) before exporting.") }
        if again {
            await session.reexport()
        } else {
            if let auto = arguments["autoPickFirst"]?.boolValue { session.autoPickFirst = auto }
            await session.export()
        }
        if let error = session.exportError { throw Failure(error) }
        guard let result = session.exportResult else { throw Failure("Nothing was exported.") }
        return .object([
            "folder": .string(result.folder.path),
            "written": .array(result.written.map { .string($0.path) }),
            "skipped": .array(result.skipped.map(JSONValue.string)),
            "oversize": .array(result.oversize.map { .string("\($0.asset): \($0.size)px is larger than the Raw image (\($0.rawWidth)x\($0.rawHeight)); not exported") }),
            "warnings": .array(result.warnings.map { .string("\($0.asset): \($0.message)") }),
            "failures": .array(result.failures.map { .string("\($0.asset): \($0.message)") }),
        ])
    }
}
