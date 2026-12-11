import CoreGraphics
import Foundation
import ImageIO
import Observation

/// One generated image offered for an Asset. Identity is the `id`, so a pick can refer to it.
struct Candidate: Identifiable, Equatable, Sendable {
    let id: UUID
    /// The image as the model returned it.
    let image: CGImage

    init(id: UUID = UUID(), image: CGImage) {
        self.id = id
        self.image = image
    }

    static func == (lhs: Candidate, rhs: Candidate) -> Bool { lhs.id == rhs.id }
}

/// Where one Asset is in a run.
enum AssetRunState: Equatable {
    /// Not started yet (also after the run stopped because the model is unavailable).
    case pending
    case generating
    case done([Candidate])
    /// This Asset's generation failed; the message is shown in place of its grid.
    case failed(String)
    /// The run was cancelled before this Asset produced Candidates.
    case cancelled
    /// The owner closed the Image Playground window for this Asset; the run moved on (ticket 09).
    case skipped

    var candidates: [Candidate] {
        if case .done(let candidates) = self { candidates } else { [] }
    }
}

/// Runs a Pack: generates Candidates for every Asset through any `ImageGenerating`, keeps the pick per Asset,
/// and exports through `PackExporter`. The "Pack session" test seam from the spec.
@MainActor
@Observable
final class PackSession {
    static let candidatesPerAsset = 4

    /// The Pack the next Generate and Export use. Change it with `update(pack:)`.
    private(set) var pack: Pack
    /// Run-level message, for example when the model is unavailable. Nil when there is nothing to say.
    private(set) var message: String?
    private(set) var isRunning = false
    /// Assets of the current run still to generate, in order, including the one generating now (ticket 09).
    /// Each leaves when it finishes, fails, is skipped or cancelled; empty when no run is going.
    private(set) var queue: [Asset] = []
    /// The Asset a "Generate another" is running for, if any.
    private(set) var generatingMore: Asset.ID?
    private var states: [Asset.ID: AssetRunState] = [:]
    private var picks: [Asset.ID: Candidate.ID] = [:]
    /// The owner's own check marks (ticket 17): true keeps an Asset out of Generate whether or not it has images,
    /// false makes Generate remake it though it has images. An Asset without an entry is checked when it has images.
    private var manualMarks: [Asset.ID: Bool] = [:]
    private let marksFile: URL?
    /// Where Candidates are kept on disk as they arrive (ticket 18#AC2); nil keeps them in memory only.
    private let candidateStore: CandidateStore?
    /// Called when a run stops at Apple's daily limit, with the names of the Assets it did not make (ticket 18#AC3).
    var onDailyLimit: (@MainActor ([String]) -> Void)?
    /// How many Assets in a row with no image in time count as the daily limit, when the window's message was not seen.
    static let timeOutsMeaningLimit = 2

    /// Export the first Candidate of every Asset the owner did not pick.
    var autoPickFirst = false
    /// Exports go to `<outputRoot>/<pack name>/`.
    var outputRoot: URL
    private(set) var isExporting = false
    /// What the last export or re-export wrote; nil before one, or when it could not start.
    private(set) var exportResult: PackExportResult?
    /// Why the last export or re-export did not start; nil when it ran.
    private(set) var exportError: String?

    private let generator: any ImageGenerating
    private let exporter: PackExporter
    private var runTask: Task<Void, Never>?

    init(
        pack: Pack,
        generator: any ImageGenerating,
        outputRoot: URL = PackExporter.defaultOutputRoot,
        exporter: PackExporter = PackExporter(),
        marksFile: URL? = nil,
        candidateStore: CandidateStore? = nil
    ) {
        self.pack = pack
        self.generator = generator
        self.outputRoot = outputRoot
        self.exporter = exporter
        self.marksFile = marksFile
        self.candidateStore = candidateStore
        manualMarks = Self.readMarks(from: marksFile).filter { mark in pack.assets.contains { $0.id == mark.key } }
        // Candidates kept from earlier sessions come back with their picks (ticket 18#AC2).
        for asset in pack.assets {
            guard let kept = candidateStore?.load(asset), !kept.candidates.isEmpty else { continue }
            states[asset.id] = .done(kept.candidates)
            if let pick = kept.pick { picks[asset.id] = pick }
        }
    }

    /// Uses `newPack` from now on (an edit in the window). Candidates and picks are kept for every Asset whose
    /// name and prompt are unchanged; an Asset that was renamed, re-prompted or removed loses them. Other edits
    /// (Style prompt, sizes, background, reference image) keep all Candidates and apply to the next Generate or Export.
    /// A run already going finishes with the Pack it started with.
    func update(pack newPack: Pack) {
        guard newPack != pack else { return }
        let unchanged = Set(pack.assets.filter { old in
            newPack.assets.contains { $0.id == old.id && $0.prompt == old.prompt }
        }.map(\.id))
        states = states.filter { unchanged.contains($0.key) }
        picks = picks.filter { unchanged.contains($0.key) }
        for asset in pack.assets where !unchanged.contains(asset.id) { candidateStore?.remove(asset.name) }
        // A mark the owner set on an Asset that is still there stays (ticket 17#AC5); an automatic mark goes with the images,
        // and a "make it again" choice goes with the Asset's old prompt.
        let remaining = Set(newPack.assets.map(\.id))
        manualMarks = manualMarks.filter { remaining.contains($0.key) && ($0.value || unchanged.contains($0.key)) }
        let namesChanged = newPack.name != pack.name || Set(pack.assets.map(\.id)) != remaining
        pack = newPack
        saveMarks()
        if namesChanged { loadEarlierExports() }
    }

    // MARK: Check marks (ticket 17)

    /// Whether Generate leaves `asset` alone: the owner's mark if there is one, else whether it has images.
    func isChecked(_ asset: Asset) -> Bool {
        manualMarks[asset.id] ?? !candidates(for: asset).isEmpty
    }

    /// The owner clicks the mark on or off. Saved with the Preset when the session has a marks file.
    func setChecked(_ checked: Bool, for asset: Asset) {
        guard pack.assets.contains(where: { $0.id == asset.id }) else { return }
        manualMarks[asset.id] = checked
        saveMarks()
    }

    private static func readMarks(from file: URL?) -> [Asset.ID: Bool] {
        guard let file, let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode(StoredMarks.self, from: data) else { return [:] }
        return Dictionary(stored.checked.map { ($0, true) } + stored.unchecked.map { ($0, false) }, uniquingKeysWith: { first, _ in first })
    }

    private func saveMarks() {
        guard let marksFile else { return }
        let stored = StoredMarks(
            checked: manualMarks.filter(\.value).keys.sorted(),
            unchecked: manualMarks.filter { !$0.value }.keys.sorted()
        )
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? FileManager.default.createDirectory(at: marksFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: marksFile, options: .atomic)
    }

    private struct StoredMarks: Codable {
        var checked: [String]
        var unchecked: [String]
    }

    /// An Asset just got images, so its mark is automatic again (a "make it again" choice has been carried out).
    private func imagesArrived(for asset: Asset) {
        if manualMarks[asset.id] == false {
            manualMarks[asset.id] = nil
            saveMarks()
        }
    }

    // MARK: Earlier images (ticket 17)

    /// What `addImages` did: the Assets that got an image, and the files that matched none or could not be read.
    struct AddImagesResult: Equatable {
        var added: [String] = []
        var notAdded: [String] = []
    }

    /// Reads `_raw/` of this Pack's output folder (earlier exports) into the Assets that have no images yet and that the
    /// owner did not turn off. Those Assets get the image as a Candidate and the pick, so they are checked and Generate
    /// skips them. Returns the Asset names filled. Nothing is written.
    @discardableResult
    func loadEarlierExports() -> [String] {
        guard !isRunning else { return [] }
        let raw = PackExporter.folder(for: pack, in: outputRoot).appending(path: PackExporter.rawFolderName, directoryHint: .isDirectory)
        guard FileManager.default.fileExists(atPath: raw.path) else { return [] }
        let names = Set(Self.imageFiles(in: [raw]).map(\.lastPathComponent))
        var filled: [String] = []
        for asset in pack.assets where candidates(for: asset).isEmpty && manualMarks[asset.id] != false {
            let file = raw.appending(path: "\(asset.name).png")
            guard names.contains(file.lastPathComponent), let image = Self.loadImage(file) else { continue }
            attach(image, to: asset)
            filled.append(asset.name)
        }
        return filled
    }

    /// Adds image files, or the image files in folders, to the Assets they are named after (`home.png`, or
    /// `home-256.png` from an export; the file without a size wins, else the largest size). A folder with a `_raw/`
    /// folder is read from that. The image is added to the Asset's Candidates, picked when the Asset had none,
    /// and the Asset is then checked. Nothing is written to the output folder until Export.
    @discardableResult
    func addImages(from urls: [URL]) -> AddImagesResult {
        var result = AddImagesResult()
        guard !isRunning else {
            message = "Wait for the run to end before adding images."
            return result
        }
        var bestFile: [Asset.ID: (url: URL, rank: Int)] = [:]
        for file in Self.imageFiles(in: urls, includeOthers: true) {
            guard Self.imageExtensions.contains(file.pathExtension.lowercased()) else {
                result.notAdded.append(file.lastPathComponent)
                continue
            }
            guard let (asset, rank) = match(file) else {
                result.notAdded.append(file.lastPathComponent)
                continue
            }
            if let current = bestFile[asset.id], current.rank >= rank { continue }
            bestFile[asset.id] = (file, rank)
        }
        for asset in pack.assets {
            guard let file = bestFile[asset.id]?.url else { continue }
            guard let image = Self.loadImage(file) else {
                result.notAdded.append(file.lastPathComponent)
                continue
            }
            attach(image, to: asset)
            result.added.append(asset.name)
        }
        return result
    }

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic"]

    /// The Asset a file is named after and how good the match is: a plain name beats a `-<size>` name, bigger sizes win.
    private func match(_ file: URL) -> (Asset, Int)? {
        let base = file.deletingPathExtension().lastPathComponent
        func asset(named name: String) -> Asset? {
            pack.assets.first { $0.name == name } ?? pack.assets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
        if let exact = asset(named: base) { return (exact, Int.max) }
        guard let dash = base.lastIndex(of: "-"), let size = Int(base[base.index(after: dash)...]),
              let sized = asset(named: String(base[..<dash])) else { return nil }
        return (sized, size)
    }

    /// Image files (by extension) among `urls` and in the folders among them; a folder's `_raw/` folder is read instead of it.
    /// Hidden files are left out. With `includeOthers` the other regular files are listed too, so they can be reported.
    private static func imageFiles(in urls: [URL], includeOthers: Bool = false) -> [URL] {
        let manager = FileManager.default
        var files: [URL] = []
        for url in urls {
            var isFolder: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &isFolder) else { continue }
            if isFolder.boolValue {
                let raw = url.appending(path: PackExporter.rawFolderName, directoryHint: .isDirectory)
                var rawIsFolder: ObjCBool = false
                let folder = manager.fileExists(atPath: raw.path, isDirectory: &rawIsFolder) && rawIsFolder.boolValue ? raw : url
                let inside = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
                files += inside.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
            } else {
                files.append(url)
            }
        }
        return includeOthers ? files : files.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
    }

    private static func loadImage(_ file: URL) -> CGImage? {
        CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    /// Adds `image` as one more Candidate of `asset`, picked when it is the first.
    private func attach(_ image: CGImage, to asset: Asset) {
        let candidate = Candidate(image: image)
        let existing = candidates(for: asset)
        states[asset.id] = .done(existing + [candidate])
        if existing.isEmpty { picks[asset.id] = candidate.id }
        candidateStore?.save(existing + [candidate], for: asset)
        if existing.isEmpty { candidateStore?.savePick(candidate.id, for: asset) }
        imagesArrived(for: asset)
    }

    /// Whether `asset` (from the Pack a run started with) is still in the current Pack unchanged.
    private func isCurrent(_ asset: Asset) -> Bool {
        pack.assets.contains { $0.id == asset.id && $0.prompt == asset.prompt }
    }

    func state(for asset: Asset) -> AssetRunState {
        states[asset.id] ?? .pending
    }

    func candidates(for asset: Asset) -> [Candidate] {
        state(for: asset).candidates
    }

    /// Chooses `candidate` for `asset`. Ignored if it is not one of that Asset's Candidates.
    func pick(_ candidate: Candidate, for asset: Asset) {
        guard candidates(for: asset).contains(candidate) else { return }
        picks[asset.id] = candidate.id
        candidateStore?.savePick(candidate.id, for: asset)
    }

    /// The Candidate the owner picked for `asset`, if any.
    func selectedCandidate(for asset: Asset) -> Candidate? {
        guard let id = picks[asset.id] else { return nil }
        return candidates(for: asset).first { $0.id == id }
    }

    /// What export will use for `asset`: the pick, else the first Candidate when `autoPickFirst` is on.
    func candidateToExport(for asset: Asset) -> Candidate? {
        selectedCandidate(for: asset) ?? (autoPickFirst ? candidates(for: asset).first : nil)
    }

    /// Saves each Asset's Candidate to export as its Raw image and writes every target size.
    func export() async {
        let raws = pack.assets.reduce(into: [Asset.ID: CGImage]()) { raws, asset in
            raws[asset.id] = candidateToExport(for: asset)?.image
        }
        guard !raws.isEmpty else {
            exportResult = nil
            exportError = "Nothing to export: pick a Candidate or turn on Auto-pick first."
            return
        }
        await exportFiles { [exporter, pack, outputRoot] () async throws(PackExportError) in
            try await exporter.export(pack, raws: raws, to: outputRoot)
        }
    }

    /// Writes every target size again from `_raw/`, using this Pack's current sizes. Never generates.
    func reexport() async {
        await exportFiles { [exporter, pack, outputRoot] () async throws(PackExportError) in
            try await exporter.reexport(pack, from: outputRoot)
        }
    }

    private func exportFiles(_ work: @escaping @Sendable () async throws(PackExportError) -> PackExportResult) async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }
        // A detached task keeps the file work off the main actor.
        let outcome = await Task.detached { () async -> Result<PackExportResult, PackExportError> in
            do throws(PackExportError) { return .success(try await work()) } catch { return .failure(error) }
        }.value
        switch outcome {
        case .success(let result):
            exportResult = result
            exportError = nil
        case .failure(let error):
            exportResult = nil
            exportError = error.localizedDescription
        }
    }

    /// The request for one Asset: text concepts are the Style prompt then the Asset prompt,
    /// low variety, personalization off, and the Pack's reference image when it has one.
    static func request(for asset: Asset, in pack: Pack, autoAccept: Bool = false) -> GenerationRequest {
        GenerationRequest(
            prompts: [pack.stylePrompt, asset.prompt],
            style: .illustration,
            count: candidatesPerAsset,
            variety: .low,
            personalization: .disabled,
            referenceImageURL: pack.referenceImageURL,
            autoAccept: autoAccept
        )
    }

    /// The Assets the next Generate makes (tickets 14 and 17): those that are not checked. An Asset is checked when it has
    /// images, or when the owner marked it; so new, re-prompted, failed, skipped and cancelled Assets are made, and
    /// finished or marked ones keep what they have. Empty when every Asset is checked.
    var assetsToGenerate: [Asset] {
        pack.assets.filter { !isChecked($0) }
    }

    /// Whether any Asset has Candidates (so "Regenerate all" would replace something).
    var hasCandidates: Bool {
        pack.assets.contains { !candidates(for: $0).isEmpty }
    }

    /// Starts a run without waiting for it (for buttons). `all` remakes every Asset (Regenerate all).
    func start(all: Bool = false) {
        guard !isRunning else { return }
        Task { await run(all: all) }
    }

    /// Generates Candidates for `assetsToGenerate` (or every Asset when `all`) in order and returns when the run ends.
    /// Assets not in the run keep their Candidates and picks. Does nothing if a run is already going.
    /// `autoAccept` (set by an agent, ADR-0004) has Extender accept each Image Playground image itself.
    /// `only` limits the run to the Assets with those names (a resumed queue, ticket 18); checked ones are still left alone.
    func run(autoAccept: Bool = false, all: Bool = false, only: [String]? = nil) async {
        await perform { [self] in await generateAll(autoAccept: autoAccept, all: all, only: only) }
    }

    /// Whether "Generate another" can run for `asset` now: no run going and the Asset has finished.
    func canGenerateMore(for asset: Asset) -> Bool {
        guard !isRunning, isCurrent(asset) else { return false }
        switch state(for: asset) {
        case .done, .skipped, .failed, .cancelled: return true
        case .pending, .generating: return false
        }
    }

    /// Generates more Candidates for one finished Asset and adds them to the ones it has (ticket 09 AC5).
    /// Earlier Candidates and the pick are kept, also when this is cancelled or fails.
    func generateMore(for asset: Asset, autoAccept: Bool = false) async {
        guard canGenerateMore(for: asset) else { return }
        await perform { [self] in await generateExtra(for: asset, autoAccept: autoAccept) }
    }

    /// Starts "Generate another" without waiting (for buttons).
    func startGeneratingMore(for asset: Asset) {
        guard canGenerateMore(for: asset) else { return }
        Task { await generateMore(for: asset) }
    }

    private func perform(_ work: @escaping @MainActor @Sendable () async -> Void) async {
        guard !isRunning else { return }
        isRunning = true
        message = nil
        let task = Task { await work() }
        runTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        runTask = nil
        queue = []
        isRunning = false
    }

    /// Stops further generation. Candidates already produced are kept; Assets not finished become `.cancelled`.
    func cancel() {
        runTask?.cancel()
    }

    private func generateAll(autoAccept: Bool, all: Bool, only: [String]?) async {
        // The run keeps the Pack and the Asset list it started with; edits made meanwhile apply to the next run.
        let pack = self.pack
        var targets = all ? pack.assets : assetsToGenerate
        if let only { targets = targets.filter { only.contains($0.name) } }
        guard !targets.isEmpty else {
            message = "Every Asset is marked generated, so there is nothing to make. Turn a mark off, or use Regenerate all, to make images again."
            return
        }
        do throws(ImageGenerationError) {
            try await generator.checkAvailability()
        } catch {
            message = error.localizedDescription
            return
        }
        // Clear the earlier results of the Assets in this run only, and only once the model is known to be usable,
        // so an unavailable re-run keeps them.
        for asset in targets {
            states[asset.id] = nil
            picks[asset.id] = nil
            candidateStore?.remove(asset.name)
        }
        queue = targets
        var timedOut: [Asset] = []
        for asset in targets {
            defer { queue.removeAll { $0.id == asset.id } }
            if Task.isCancelled {
                setState(.cancelled, for: asset)
                continue
            }
            setState(.generating, for: asset)
            do throws(ImageGenerationError) {
                let images = try await generator.generate(Self.request(for: asset, in: pack, autoAccept: autoAccept))
                setState(images.isEmpty
                    ? .failed("The model returned no images.")
                    : .done(images.map { Candidate(image: $0) }), for: asset)
            } catch .unavailable where Task.isCancelled {
                setState(.cancelled, for: asset)
            } catch .unavailable {
                // The model went away: stop with one message instead of failing every Asset.
                setState(.pending, for: asset)
                message = ImageGenerationError.unavailable.localizedDescription
                return
            } catch .cancelled {
                // Cancelled without a run Cancel: the owner closed the Image Playground window, so skip this Asset.
                setState(Task.isCancelled ? .cancelled : .skipped, for: asset)
            } catch .dailyLimit where !Task.isCancelled {
                stopAtDailyLimit(left: [asset] + queue.filter { $0.id != asset.id })
                return
            } catch .timedOut(let reason) where !Task.isCancelled {
                timedOut.append(asset)
                if timedOut.count >= Self.timeOutsMeaningLimit {
                    // Assets in a row with no image: most likely the limit, with its message not seen (ticket 18#AC1).
                    stopAtDailyLimit(left: timedOut + queue.filter { $0.id != asset.id })
                    return
                }
                setState(.failed(ImageGenerationError.timedOut(reason).localizedDescription), for: asset)
                continue
            } catch {
                setState(Task.isCancelled ? .cancelled : .failed(error.localizedDescription), for: asset)
            }
            timedOut = []
        }
    }

    /// Ends the run at Apple's daily limit (ticket 18#AC3): the Assets in `left` go back to pending, the run says how far
    /// it got, and `onDailyLimit` gets their names so they can be tried again later.
    private func stopAtDailyLimit(left: [Asset]) {
        for asset in left { setState(.pending, for: asset) }
        let done = pack.assets.filter(isChecked).count
        message = "Apple's daily image limit was reached: \(done) of \(pack.assets.count) Assets done."
        onDailyLimit?(left.map(\.name))
    }

    private func generateExtra(for asset: Asset, autoAccept: Bool) async {
        generatingMore = asset.id
        defer { generatingMore = nil }
        let pack = self.pack
        do throws(ImageGenerationError) {
            let images = try await generator.generate(Self.request(for: asset, in: pack, autoAccept: autoAccept))
            guard isCurrent(asset), !images.isEmpty else { return }
            setState(.done(candidates(for: asset) + images.map { Candidate(image: $0) }), for: asset)
        } catch .cancelled {
            // Closing the window or Cancel keeps what the Asset already had.
        } catch {
            message = "\(asset.name): \(error.localizedDescription)"
        }
    }

    /// Records a run result, unless the Asset was renamed, re-prompted or removed since the run started.
    private func setState(_ state: AssetRunState, for asset: Asset) {
        guard isCurrent(asset) else { return }
        states[asset.id] = state
        if case .done(let candidates) = state {
            candidateStore?.save(candidates, for: asset)
            imagesArrived(for: asset)
        }
    }
}
