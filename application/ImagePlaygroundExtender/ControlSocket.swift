import Darwin
import Foundation

/// Wire format on the control socket (ADR-0003): one request line `{"tool": ..., "arguments": {...}}`,
/// one reply line `{"ok": ...}` or `{"error": "..."}`, then the connection closes.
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

    static func noSigPipe(_ fd: Int32) {
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }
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
    private let lock = NSLock()
    private var listener: Int32 = -1

    init(socketPath: String = ControlServer.defaultSocketPath, handle: @escaping @Sendable (String, JSONValue) async -> ControlReply) {
        self.socketPath = socketPath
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
    }

    private func acceptLoop(_ fd: Int32) {
        while true {
            let connection = accept(fd, nil, nil)
            if connection < 0 {
                if lock.withLock({ listener }) != fd { return }
                continue
            }
            ControlWire.noSigPipe(connection)
            serve(connection)
            close(connection)
        }
    }

    /// Runs on the socket thread; waits for the async handler with a semaphore (one request at a time).
    private func serve(_ connection: Int32) {
        guard let line = ControlWire.readLine(connection) else { return }
        guard let request = JSONValue.parse(line), let tool = request["tool"]?.stringValue else {
            ControlWire.write(ControlWire.reply(.failure("This is not a valid request: send one line {\"tool\": ..., \"arguments\": {...}}.")), to: connection)
            return
        }
        let arguments = request["arguments"] ?? .object([:])
        let box = ReplyBox()
        let done = DispatchSemaphore(value: 0)
        let handle = self.handle
        Task {
            box.set(await handle(tool, arguments))
            done.signal()
        }
        done.wait()
        ControlWire.write(ControlWire.reply(box.get()), to: connection)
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
    static let notRunning = "Image Playground Extender is not running. Open Image Playground Extender, then try again."

    func call(tool: String, arguments: JSONValue) async -> ControlReply {
        await send(line: JSONValue.object(["tool": .string(tool), "arguments": arguments]).description)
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
        guard var address = ControlWire.makeAddress(path) else { return .failure("Socket path too long: \(path)") }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return .failure(notRunning) }
        defer { close(fd) }
        ControlWire.noSigPipe(fd)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return .failure(notRunning) }
        ControlWire.write(line, to: fd)
        guard let text = ControlWire.readLine(fd), let reply = JSONValue.parse(text) else {
            return .failure("Image Playground Extender closed the connection without answering.")
        }
        if let message = reply["error"]?.stringValue { return .failure(message) }
        return .ok(reply["ok"] ?? .null)
    }
}
