import Foundation
import Darwin

struct AgentRPCRequest: Codable {
    enum Kind: String, Codable { case agent, verify }
    var kind: Kind
    var arguments: [String]
    var controllerAddress: String?
}

struct AgentRPCResponse: Codable {
    var status: Int32
    var output: String
}

private final class AgentRPCResponseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = AgentRPCResponse(status: 1, output: "MuseLinkMac is not ready.\n")
    func set(_ value: AgentRPCResponse) { lock.lock(); stored = value; lock.unlock() }
    func get() -> AgentRPCResponse { lock.lock(); defer { lock.unlock() }; return stored }
}

enum AgentCommandPolicy {
    private static let verbs: Set<String> = [
        "snapshot", "find", "screenshot", "get", "is", "click", "double-click", "triple-click", "right-click",
        "type", "set-value", "clear", "focus", "select", "toggle", "check", "uncheck", "expand", "collapse",
        "scroll", "scroll-to", "press", "key-down", "key-up", "hover", "drag", "mouse-move", "mouse-click",
        "mouse-down", "mouse-up", "mouse-wheel", "wait", "status", "permissions", "list-windows", "list-displays",
        "list-apps", "focus-window", "resize-window", "move-window", "minimize", "maximize", "restore", "list-surfaces",
        "open-system-surface", "list-notifications", "dismiss-notification", "dismiss-all-notifications", "notification-action",
        "clipboard-get", "clipboard-set", "clipboard-clear", "batch", "session", "trace", "cursor-overlay"
    ]

    static func validate(_ arguments: [String]) -> String? {
        guard !arguments.isEmpty, arguments.count <= 128 else { return "A supported agent-desktop command is required." }
        guard verbs.contains(arguments[0]) else { return "Unsupported agent-desktop operation: \(arguments[0])" }
        guard arguments.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 4096 && $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } }) else {
            return "Command arguments contain an empty or invalid value."
        }
        return nil
    }
}

/// The SSH-launched copy of MuseLinkMac is only a transport shim. It connects
/// to a mode-0600, per-user local socket; only the already-running GUI app
/// starts agent-desktop and therefore becomes its TCC responsible process.
enum AgentGatewayClient {
    static var socketPath: String { "/tmp/muselinkmac-\(getuid()).sock" }

    static func forward(_ request: AgentRPCRequest) -> AgentRPCResponse {
        var info = stat()
        guard lstat(socketPath, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFSOCK,
              info.st_uid == getuid(),
              (info.st_mode & 0o077) == 0 else {
            return .init(status: 1, output: "MuseLinkMac is not running or its local control socket is unsafe. Start the app and retry.\n")
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return .init(status: 1, output: "Cannot create a local control connection.\n") }
        defer { close(fd) }
        guard connectUnix(fd, path: socketPath) == 0 else {
            return .init(status: 1, output: "Cannot reach the running MuseLinkMac app. Open the app and retry.\n")
        }

        var peerUID: uid_t = 0
        var peerGID: gid_t = 0
        guard getpeereid(fd, &peerUID, &peerGID) == 0, peerUID == getuid() else {
            return .init(status: 1, output: "The local control socket peer could not be authenticated.\n")
        }
        do {
            var data = try JSONEncoder().encode(request)
            data.append(0x0A)
            guard writeAll(fd, data) else { return .init(status: 1, output: "Could not send the local control request.\n") }
            guard let reply = readLine(fd, maximum: 32 * 1024 * 1024),
                  let response = try? JSONDecoder().decode(AgentRPCResponse.self, from: reply) else {
                return .init(status: 1, output: "The running app returned an invalid control response.\n")
            }
            return response
        } catch {
            return .init(status: 1, output: "Could not encode the local control request.\n")
        }
    }

    private static func connectUnix(_ fd: Int32, path: String) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return -1 }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
        }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    fileprivate static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return false }
            var sent = 0
            while sent < raw.count {
                let result = Darwin.write(fd, base.advanced(by: sent), raw.count - sent)
                if result < 0 { if errno == EINTR { continue }; return false }
                if result == 0 { return false }
                sent += result
            }
            return true
        }
    }

    fileprivate static func readLine(_ fd: Int32, maximum: Int) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while data.count < maximum {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 { if errno == EINTR { continue }; return nil }
            if count == 0 { return nil }
            if let newline = buffer[..<count].firstIndex(of: 0x0A) {
                data.append(contentsOf: buffer[..<newline])
                return data
            }
            data.append(contentsOf: buffer[..<count])
        }
        return nil
    }
}

@MainActor final class AgentGatewayServer {
    private weak var model: AppModel?
    private var listeningFD: Int32 = -1
    private var isRunning = false

    func start(model: AppModel) throws {
        guard !isRunning else { return }
        self.model = model
        let path = AgentGatewayClient.socketPath
        var existing = stat()
        if lstat(path, &existing) == 0 {
            guard (existing.st_mode & S_IFMT) == S_IFSOCK, existing.st_uid == getuid() else {
                throw InputError.invalid("The MuseLinkMac local socket path is occupied by an unexpected file; it was not removed.")
            }
            guard unlink(path) == 0 else { throw InputError.invalid("Could not remove the stale MuseLinkMac local socket.") }
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw InputError.invalid("Could not create the MuseLinkMac local socket.") }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { close(fd); throw InputError.invalid("The local socket path is too long.") }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(path, mode_t(0o600)) == 0, listen(fd, 16) == 0 else {
            close(fd); unlink(path)
            throw InputError.invalid("Could not secure or start the MuseLinkMac local control socket.")
        }
        listeningFD = fd
        isRunning = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in self?.acceptLoop(fd) }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        if listeningFD >= 0 { Darwin.shutdown(listeningFD, SHUT_RDWR); close(listeningFD); listeningFD = -1 }
        let path = AgentGatewayClient.socketPath
        var info = stat()
        if lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFSOCK, info.st_uid == getuid() { unlink(path) }
    }

    nonisolated private func acceptLoop(_ fd: Int32) {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in self?.serve(client) }
        }
    }

    nonisolated private func serve(_ fd: Int32) {
        defer { close(fd) }
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid(),
              let data = AgentGatewayClient.readLine(fd, maximum: 64 * 1024),
              let request = try? JSONDecoder().decode(AgentRPCRequest.self, from: data) else {
            let error = AgentRPCResponse(status: 1, output: "Invalid or unauthorized local control request.\n")
            if let encoded = try? JSONEncoder().encode(error) { _ = AgentGatewayClient.writeAll(fd, encoded + Data([0x0A])) }
            return
        }

        let semaphore = DispatchSemaphore(value: 0)
        let resultBox = AgentRPCResponseBox()
        Task { @MainActor [weak self] in
            guard let self, let model = self.model else { semaphore.signal(); return }
            resultBox.set(await model.handleRemoteRequest(request))
            semaphore.signal()
        }
        semaphore.wait()
        if let encoded = try? JSONEncoder().encode(resultBox.get()) { _ = AgentGatewayClient.writeAll(fd, encoded + Data([0x0A])) }
    }
}
