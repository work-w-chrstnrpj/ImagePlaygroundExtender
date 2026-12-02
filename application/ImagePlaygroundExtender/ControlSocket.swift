import Darwin
import Foundation

/// Wire format on the control socket (ADR-0003): one request line `{"tool": ..., "arguments": {...}, "session": ...}`,
/// one reply line `{"ok": ...}` or `{"error": "..."}`, then the connection closes. A presence line
/// `{"hello": {"session": ..., "client": ..., "version": ...}}` instead keeps the connection open for the whole agent
/// session; the app sees the agent leave when it closes.
private enum ControlWire {
    static func reply(_ reply: ControlReply) -> String {
        switch reply {
        case .ok(let value): JSONValue.object(["ok": value]).description
        case .failure(let message): JSONValue.object(["error": .string(message)]).description
        }
    }

    static func makeAddress(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        return address
    }

    /// Reads up to the first newline (or the end), at most 16 MB.
    static func readLine(_ fd: Int32) -> String? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while data.count < 16 << 20 {
            let count = read(fd, &buffer, buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
            if buffer[..<count].contains(10) { break }
        }
        guard !data.isEmpty else { return nil }
        if let newline = data.firstIndex(of: 10) { data = data[..<newline] }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ text: String, to fd: Int32) {
        let bytes = Array((text + "\n").utf8)
        var sent = 0
        while sent < bytes.count {
            let count = bytes[sent...].withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if count <= 0 { return }
            sent += count
        }
    }

    /// A connected socket, or nil when nothing listens at `path`.
    static func connect(_ path: String) -> Int32? {
        guard var address = makeAddress(path) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        noSigPipe(fd)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { close(fd); return nil }
        return fd
    }

    static func noSigPipe(_ fd: Int32) {
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }
}

/// What the app hears on the control socket; drives the agent status in the window.
enum ControlEvent: Sendable, Equatable {
    case connected(session: String, client: String, version: String)
    case disconnected(session: String)
    case began(tool: String, session: String?)
    case ended(tool: String, session: String?, ok: Bool)
}

/// Listens on the control socket inside the app and answers each request with `handle`. The socket file is mode 0600
/// in a 0700 folder, so only the owner's account can connect. One request at a time.
final class ControlServer: @unchecked Sendable {
    static var defaultSocketPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/ImagePlaygroundExtender/control.sock").path
    }

    struct StartError: Error, LocalizedError {
        let errorDescription: String?
    }

    let socketPath: String
    private let handle: @Sendable (String, JSONValue) async -> ControlReply
    private let onEvent: @Sendable (ControlEvent) -> Void
    private let lock = NSLock()
    private var listener: Int32 = -1
    /// Open presence connections, closed by `stop()`.
    private var presences: Set<Int32> = []

    init(
        socketPath: String = ControlServer.defaultSocketPath,
        onEvent: @escaping @Sendable (ControlEvent) -> Void = { _ in },
        handle: @escaping @Sendable (String, JSONValue) async -> ControlReply
    ) {
        self.socketPath = socketPath
        self.onEvent = onEvent
        self.handle = handle
    }

    /// Starts listening; does nothing if already listening.
    func start() throws {
        guard lock.withLock({ listener }) < 0 else { return }
        let folder = (socketPath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        guard var address = ControlWire.makeAddress(socketPath) else { throw StartError(errorDescription: "Socket path too long: \(socketPath)") }
        unlink(socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw StartError(errorDescription: "socket() failed: \(errno)") }
        let oldMask = umask(0o177)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        umask(oldMask)
        guard bound == 0, chmod(socketPath, 0o600) == 0, listen(fd, 8) == 0 else {
            close(fd)
            throw StartError(errorDescription: "Could not listen on \(socketPath): errno \(errno)")
        }
        lock.withLock { listener = fd }
        let thread = Thread { [self] in acceptLoop(fd) }
        thread.name = "ImagePlaygroundExtender control socket"
        thread.start()
    }

    func stop() {
        let fd = lock.withLock { () -> Int32 in
            let fd = listener
            listener = -1
            return fd
        }
        guard fd >= 0 else { return }
        shutdown(fd, SHUT_RDWR)
        close(fd)
        unlink(socketPath)
        for presence in lock.withLock({ presences }) { shutdown(presence, SHUT_RDWR) }
    }

    private func acceptLoop(_ fd: Int32) {
        while true {
            let connection = accept(fd, nil, nil)
            if connection < 0 {
                if lock.withLock({ listener }) != fd { return }
                continue
            }
            ControlWire.noSigPipe(connection)
            if !serve(connection) { close(connection) }
        }
    }

    /// Keeps a presence connection open on its own thread until the agent's `--mcp` process closes it.
    private func hold(_ connection: Int32, session: String) {
        lock.withLock { _ = presences.insert(connection) }
        let onEvent = self.onEvent
        let thread = Thread { [self] in
            var byte: UInt8 = 0
            while read(connection, &byte, 1) > 0 {}
            lock.withLock { _ = presences.remove(connection) }
            close(connection)
            onEvent(.disconnected(session: session))
        }
        thread.name = "ImagePlaygroundExtender agent presence"
        thread.start()
    }

    /// Runs on the socket thread; waits for the async handler with a semaphore (one request at a time).
    /// Returns true when the connection was kept open as a presence connection.
    private func serve(_ connection: Int32) -> Bool {
        guard let line = ControlWire.readLine(connection) else { return false }
        let request = JSONValue.parse(line)
        if let hello = request?["hello"], let session = hello["session"]?.stringValue {
            onEvent(.connected(session: session, client: hello["client"]?.stringValue ?? "", version: hello["version"]?.stringValue ?? ""))
            hold(connection, session: session)
            return true
        }
        guard let request, let tool = request["tool"]?.stringValue else {
            ControlWire.write(ControlWire.reply(.failure("This is not a valid request: send one line {\"tool\": ..., \"arguments\": {...}}.")), to: connection)
            return false
        }
        let arguments = request["arguments"] ?? .object([:])
        let session = request["session"]?.stringValue
        onEvent(.began(tool: tool, session: session))
        let box = ReplyBox()
        let done = DispatchSemaphore(value: 0)
        let handle = self.handle
        Task {
            box.set(await handle(tool, arguments))
            done.signal()
        }
        done.wait()
        let reply = box.get()
        if case .ok = reply { onEvent(.ended(tool: tool, session: session, ok: true)) } else { onEvent(.ended(tool: tool, session: session, ok: false)) }
        ControlWire.write(ControlWire.reply(reply), to: connection)
        return false
    }
}

private final class ReplyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var reply: ControlReply = .failure("No reply.")
    func set(_ value: ControlReply) { lock.withLock { reply = value } }
    func get() -> ControlReply { lock.withLock { reply } }
}

/// Calls the running app over the control socket. Used by `--mcp` mode.
struct ControlClient: Sendable {
    let socketPath: String
    /// The `--mcp` process's session, sent with each call so the app knows which agent is working.
    var session: String? = nil
    static let notRunning = "Image Playground Extender is not running. Open Image Playground Extender, then try again."

    func call(tool: String, arguments: JSONValue) async -> ControlReply {
        var request: JSONValue = .object(["tool": .string(tool), "arguments": arguments])
        if let session { request["session"] = .string(session) }
        return await send(line: request.description)
    }

    /// Sends one raw line and reads the reply (blocking IO runs off the Swift concurrency pool).
    func send(line: String) async -> ControlReply {
        let path = socketPath
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: Self.exchange(line, path: path))
            }
        }
    }

    private static func exchange(_ line: String, path: String) -> ControlReply {
        guard ControlWire.makeAddress(path) != nil else { return .failure("Socket path too long: \(path)") }
        guard let fd = ControlWire.connect(path) else { return .failure(notRunning) }
        defer { close(fd) }
        ControlWire.write(line, to: fd)
        guard let text = ControlWire.readLine(fd), let reply = JSONValue.parse(text) else {
            return .failure("Image Playground Extender closed the connection without answering.")
        }
        if let message = reply["error"]?.stringValue { return .failure(message) }
        return .ok(reply["ok"] ?? .null)
    }
}

/// The `--mcp` process's side of presence: says hello to the app and keeps the connection open, reconnecting every
/// `retryInterval` while the app is closed, until `stop()`.
final class PresenceLink: @unchecked Sendable {
    let socketPath: String
    let session: String
    var retryInterval: TimeInterval = 2
    private let lock = NSLock()
    private var running = false
    private var fd: Int32 = -1

    init(socketPath: String, session: String) {
        self.socketPath = socketPath
        self.session = session
    }

    /// Starts once; later calls do nothing.
    func start(client: String, version: String) {
        guard lock.withLock({ () -> Bool in defer { running = true }; return !running }) else { return }
        let hello = JSONValue.object(["hello": .object([
            "session": .string(session), "client": .string(client), "version": .string(version),
        ])]).description
        let thread = Thread { [self] in
            while lock.withLock({ running }) {
                if let fd = ControlWire.connect(socketPath) {
                    lock.withLock { self.fd = fd }
                    if lock.withLock({ running }) {
                        ControlWire.write(hello, to: fd)
                        var byte: UInt8 = 0
                        while read(fd, &byte, 1) > 0 {}
                    }
                    lock.withLock { self.fd = -1 }
                    close(fd)
                }
                if lock.withLock({ running }) { Thread.sleep(forTimeInterval: retryInterval) }
            }
        }
        thread.name = "ImagePlaygroundExtender presence"
        thread.start()
    }

    func stop() {
        let fd = lock.withLock { () -> Int32 in running = false; return self.fd }
        if fd >= 0 { shutdown(fd, SHUT_RDWR) }
    }
}
