import AppKit
import Foundation
import Observation

/// The Assets of one Preset that Apple's daily limit stopped, and when to try them again (ticket 18).
struct ResumeQueue: Codable, Equatable, Identifiable, Sendable {
    var presetID: UUID
    var presetName: String
    /// The names of the Assets not made yet, in order.
    var assets: [String]
    /// How many Assets the Pack had when the queue was saved.
    var total: Int
    var nextTry: Date
    /// Paused queues are not tried on their own; Resume now still runs them.
    var paused = false

    var id: UUID { presetID }
}

/// Saves the Assets a daily limit stopped, tries them again on a schedule, and carries on once Apple's limit has reset
/// (ticket 18). The queue lives in a file, so it survives quitting; `ResumeAgent` reopens Extender when a try is due.
/// A resumed run accepts each image itself (ADR-0004), because nobody may be at the Mac.
@MainActor
@Observable
final class ResumeController {
    static let defaultRetryMinutes = 120

    private(set) var queues: [ResumeQueue] = []
    /// Minutes between tries. Kept in the queue file.
    var retryMinutes: Int = ResumeController.defaultRetryMinutes {
        didSet { save() }
    }
    /// The Preset being resumed now, if any.
    private(set) var resuming: UUID?

    private let library: PresetLibraryModel
    private let queueFile: URL
    private let now: @MainActor () -> Date
    private var limitHitWhileResuming = false

    init(library: PresetLibraryModel, queueFile: URL, now: @escaping @MainActor () -> Date = { Date() }) {
        self.library = library
        self.queueFile = queueFile
        self.now = now
        if let stored = Self.read(queueFile) {
            queues = stored.queues
            retryMinutes = stored.retryMinutes
        }
        library.onDailyLimit = { [weak self] preset, left in self?.record(preset: preset, assetsLeft: left) }
    }

    // MARK: Recording

    /// A run of `preset` stopped at the limit with `assetsLeft` not made: keep them and set the next try.
    func record(preset: PackDraft, assetsLeft: [String]) {
        if resuming == preset.id { limitHitWhileResuming = true }
        let old = queues.first { $0.presetID == preset.id }
        let queue = ResumeQueue(
            presetID: preset.id, presetName: preset.name, assets: assetsLeft, total: preset.assets.count,
            nextTry: now().addingTimeInterval(Double(retryMinutes) * 60), paused: old?.paused ?? false
        )
        if let index = queues.firstIndex(where: { $0.presetID == preset.id }) {
            queues[index] = queue
        } else {
            queues.append(queue)
        }
        save()
    }

    /// "Daily limit reached: 34 of 145 done. Next try at 14:00." (or "Paused: …").
    func summary(of queue: ResumeQueue) -> String {
        let done = "\(queue.total - queue.assets.count) of \(queue.total) done."
        if queue.paused { return "Daily limit reached: \(done) Paused." }
        return "Daily limit reached: \(done) Next try at \(queue.nextTry.formatted(date: .omitted, time: .shortened))."
    }

    // MARK: Trying again

    /// Runs every queue whose next try has come and that is not paused, one after another.
    func tick() async {
        for queue in queues where !queue.paused && queue.nextTry <= now() {
            await resume(queue.presetID)
        }
    }

    /// The Mac woke: a try that fell due while it slept runs now (ticket 18#AC6).
    func didWake() async {
        await tick()
    }

    /// Tries the queue of `presetID` now, paused or not.
    func resumeNow(presetID: UUID) async {
        await resume(presetID)
    }

    func setPaused(_ paused: Bool, presetID: UUID) {
        guard let index = queues.firstIndex(where: { $0.presetID == presetID }) else { return }
        queues[index].paused = paused
        save()
    }

    func clear(presetID: UUID) {
        queues.removeAll { $0.presetID == presetID }
        save()
    }

    private func resume(_ presetID: UUID) async {
        guard resuming == nil, library.session?.isRunning != true,
              let queue = queues.first(where: { $0.presetID == presetID }) else { return }
        guard library.presets.contains(where: { $0.id == presetID }) else {
            clear(presetID: presetID) // the Preset was deleted
            return
        }
        library.select(presetID)
        guard let session = library.session, library.selectedID == presetID else { return }
        resuming = presetID
        limitHitWhileResuming = false
        defer { resuming = nil }
        // Move the next try on first, so a crash during the run does not retry at once in a loop.
        if let index = queues.firstIndex(where: { $0.presetID == presetID }) {
            queues[index].nextTry = now().addingTimeInterval(Double(retryMinutes) * 60)
            save()
        }
        await session.run(autoAccept: true, only: queue.assets)
        guard !limitHitWhileResuming else { return } // `record` already saved what is left
        // A cancelled run keeps the Assets it did not reach; failed ones are dropped (they would fail again).
        let left = queue.assets.filter { name in
            guard let asset = session.pack.assets.first(where: { $0.name == name }), !session.isChecked(asset) else { return false }
            return session.state(for: asset) == .cancelled || session.state(for: asset) == .pending
        }
        if left.isEmpty {
            clear(presetID: presetID)
        } else if let index = queues.firstIndex(where: { $0.presetID == presetID }) {
            queues[index].assets = left
            save()
        }
    }

    // MARK: File

    private struct Stored: Codable {
        var retryMinutes: Int
        var queues: [ResumeQueue]
    }

    private static func read(_ file: URL) -> Stored? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(Stored(retryMinutes: retryMinutes, queues: queues)) else { return }
        try? FileManager.default.createDirectory(at: queueFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: queueFile, options: .atomic)
    }

    /// Whether a queue in `queueFile` is due for a try at `now` (for the launch agent's check, without the app).
    nonisolated static func isTryDue(queueFile: URL, now: Date) -> Bool {
        guard let data = try? Data(contentsOf: queueFile),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return false }
        return stored.queues.contains { !$0.paused && $0.nextTry <= now }
    }
}

/// The per-user launch agent behind "Resume when Extender is closed" (ticket 18#AC5). It runs
/// `ImagePlaygroundExtender --resume-check` at login and every 15 minutes; that check opens Extender in the background
/// only when a queued try is due. Installing writes the plist to `~/Library/LaunchAgents` and loads it with launchctl.
struct ResumeAgent: Sendable {
    static let label = "local.ImagePlaygroundExtender.resume"
    static let checkInterval = 900

    let folder: URL
    let executable: URL
    let launchctl: @Sendable ([String]) throws -> Void

    static var live: ResumeAgent {
        ResumeAgent(
            folder: URL.libraryDirectory.appending(path: "LaunchAgents", directoryHint: .isDirectory),
            executable: Bundle.main.executableURL ?? URL(filePath: CommandLine.arguments[0]),
            launchctl: runLaunchctl
        )
    }

    var plistFile: URL { folder.appending(path: "\(Self.label).plist") }
    var isInstalled: Bool { FileManager.default.fileExists(atPath: plistFile.path) }
    private var domain: String { "gui/\(getuid())" }

    func install() throws {
        if isInstalled { try? launchctl(["bootout", "\(domain)/\(Self.label)"]) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [executable.path, "--resume-check"],
            "RunAtLoad": true,
            "StartInterval": Self.checkInterval,
            "ProcessType": "Background",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistFile, options: .atomic)
        try launchctl(["bootstrap", domain, plistFile.path])
    }

    func uninstall() throws {
        try? launchctl(["bootout", "\(domain)/\(Self.label)"])
        if isInstalled { try FileManager.default.removeItem(at: plistFile) }
    }

    struct LaunchctlError: LocalizedError {
        let status: Int32
        let arguments: [String]
        var errorDescription: String? { "launchctl \(arguments.first ?? "") failed (status \(status))." }
    }

    @Sendable static func runLaunchctl(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LaunchctlError(status: process.terminationStatus, arguments: arguments) }
    }

    /// The launch agent's check (`--resume-check`): opens Extender in the background when a try is due and it is not
    /// already running (a running Extender tries on its own). Returns whether it opened the app.
    @discardableResult
    static func checkAndOpen(queueFile: URL, now: Date = Date()) -> Bool {
        guard ResumeController.isTryDue(queueFile: queueFile, now: now) else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        let others = Bundle.main.bundleIdentifier.map {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0).filter { $0.processIdentifier != me }
        } ?? []
        guard others.isEmpty else { return false }
        let open = Process()
        open.executableURL = URL(filePath: "/usr/bin/open")
        open.arguments = ["-g", Bundle.main.bundleURL.path]
        do { try open.run() } catch { return false }
        open.waitUntilExit()
        return open.terminationStatus == 0
    }
}
