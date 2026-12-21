import Foundation

struct AppConfig: Codable, Equatable {
    var language = "system"
    var hostName = Host.current().localizedName ?? "Mac"
    var tailscaleIP = ""
    var magicDNS = ""
    var sshUser = NSUserName()
    var sshPort = 22
    var publicKey = ""
    var authKeyStored = false
    var completedSetup = false
    var keepAwake = false
    var confirmedNetwork = false
    var confirmedAwake = false
    var confirmedTailscaleStartup = false
    var sshCommand: String { "ssh -p \(sshPort) \(sshUser)@\(tailscaleIP)" }
}

enum InputError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let s) = self { return s }; return nil }
}

enum Validation {
    static func ip(_ value: String) -> Bool {
        let p = value.split(separator: ".", omittingEmptySubsequences: false)
        guard p.count == 4, p.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) && $0.count <= 3 }),
              let first = Int(p[0]), let second = Int(p[1]), first == 100, (64...127).contains(second) else { return false }
        return p.allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
    }
    static func dns(_ v: String) -> Bool {
        guard v.count <= 253, v.hasSuffix(".ts.net"), !v.contains("\n") else { return false }
        return v.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { s in
            !s.isEmpty && s.count <= 63 && s.first != "-" && s.last != "-" && s.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        }
    }
    static func user(_ v: String) -> Bool { v.range(of: "^[a-zA-Z_][a-zA-Z0-9_.-]{0,63}$", options: .regularExpression) != nil }
    static func authKey(_ v: String) -> Bool { v.range(of: "^tskey-auth-[A-Za-z0-9_-]{10,200}$", options: .regularExpression) != nil }
    static func publicKey(_ input: String) throws -> String {
        let line = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.contains("\n"), !line.contains("\r"), !line.contains("PRIVATE KEY") else { throw InputError.invalid("Paste one SSH public key, never a private key.") }
        let parts = line.split(whereSeparator: \.isWhitespace)
        guard parts.count >= 2, ["ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521", "sk-ssh-ed25519@openssh.com", "sk-ecdsa-sha2-nistp256@openssh.com"].contains(String(parts[0])), let data = Data(base64Encoded: String(parts[1])), data.count >= 32 else { throw InputError.invalid("Paste one valid OpenSSH public key without options.") }
        let b = [UInt8](data)
        guard b.count >= 4 else { throw InputError.invalid("Invalid SSH public key.") }
        let n = b[0..<4].reduce(0) { ($0 << 8) | Int($1) }
        guard n > 0, n <= b.count - 4, String(data: data.subdata(in: 4..<(4+n)), encoding: .utf8) == String(parts[0]) else { throw InputError.invalid("Invalid SSH public key.") }
        return line
    }
    static func config(_ c: AppConfig) throws {
        guard ip(c.tailscaleIP) else { throw InputError.invalid("Enter a Tailscale IPv4 address in 100.64.0.0/10.") }
        guard dns(c.magicDNS) else { throw InputError.invalid("Enter the full MagicDNS name ending in .ts.net.") }
        guard user(c.sshUser), (1...65535).contains(c.sshPort) else { throw InputError.invalid("Check the SSH username and port (1–65535).") }
        guard !c.hostName.isEmpty, c.hostName.count <= 100, !c.hostName.contains(where: { $0.isNewline || $0 == "`" }) else { throw InputError.invalid("Enter a device name on one line without backticks.") }
        if !c.publicKey.isEmpty { _ = try publicKey(c.publicKey) }
    }
}

func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

struct ServiceHealth: Equatable {
    var healthy = false
    var detail = "Not checked"
    var connectedAt: Date?
    var disconnectedAt: Date?
    mutating func update(_ ok: Bool, _ text: String, now: Date = Date()) {
        if ok && !healthy { connectedAt = now }
        if !ok && healthy { disconnectedAt = now; connectedAt = nil }
        healthy = ok; detail = text
    }
}

/// A copy of the information returned by `tailscale status --json`.  Keeping
/// the backend state separate from the UI health flag lets the wizard explain
/// the difference between a missing client, a client that is not running, an
/// account that still needs login, and a connected client whose data cannot
/// be read.
struct TailscaleStatus {
    var backendState: String
    var running: Bool
    var ip: String
    var dns: String
    var route: String
    var selfPresent: Bool

    static func parse(_ data: Data) throws -> TailscaleStatus {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InputError.invalid("Tailscale returned non-JSON output.")
        }
        let me = root["Self"] as? [String: Any] ?? [:]
        let ips = (me["TailscaleIPs"] as? [String] ?? [])
            .compactMap { $0 }
        let peers = (root["Peer"] as? [String: [String: Any]] ?? [:]).values.filter { $0["Active"] as? Bool == true }
        let direct = peers.filter { !(($0["CurAddr"] as? String ?? "").isEmpty) }.count
        let relay = peers.filter { ($0["CurAddr"] as? String ?? "").isEmpty && !(($0["Relay"] as? String ?? "").isEmpty) }.count
        let route = peers.isEmpty ? "No active peer" : "\(direct) direct / \(relay) relay"
        let state = root["BackendState"] as? String ?? "Unknown"
        let ip = ips.first(where: Validation.ip) ?? ""
        let dns = (me["DNSName"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return .init(backendState: state,
                     running: state == "Running" && me["Online"] as? Bool == true,
                     ip: ip,
                     dns: dns,
                     route: route,
                     selfPresent: !me.isEmpty)
    }
}

struct CheckRecord: Codable, Identifiable {
    var id = UUID()
    var time = Date()
    var operation: String
    var success: Bool
    var output: String
}

struct LatencySample: Identifiable, Codable {
    var id = UUID()
    var time = Date()
    var milliseconds: Double?
}

struct ActivityEvent: Identifiable {
    enum Kind: Equatable { case activity, log }
    var id: UUID
    var time: Date
    var kind: Kind
    var source: String
    var title: String
    var detail: String
    var success: Bool?

    static func record(_ value: CheckRecord) -> ActivityEvent {
        .init(id: value.id, time: value.time, kind: .activity, source: value.operation, title: value.operation,
              detail: value.output, success: value.success)
    }
    static func log(_ value: LogEntry) -> ActivityEvent {
        .init(id: value.id, time: value.time, kind: .log, source: value.source, title: value.source,
              detail: value.message, success: nil)
    }
}

struct AgentInstallation: Identifiable, Equatable {
    let path: String
    let version: String
    let canonical: Bool
    var id: String { path }
}
struct LogEntry: Codable, Identifiable {
    var id = UUID()
    var time = Date()
    var source: String
    var message: String
}

enum Redaction {
    static func clean(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "tskey-[A-Za-z0-9_-]+", with: "[REDACTED]", options: .regularExpression)
        result = result.replacingOccurrences(of: "-----BEGIN [^-]*PRIVATE KEY-----[\\s\\S]*?-----END [^-]*PRIVATE KEY-----", with: "[PRIVATE KEY REDACTED]", options: .regularExpression)
        return String(result.prefix(64_000))
    }
}

struct AgentPermissions {
    var accessibility: Bool
    var screenRecording: Bool
    var automation: Bool
    var allGranted: Bool { accessibility && screenRecording && automation }
    static func parse(_ data: Data) -> AgentPermissions {
        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let d = root["data"] as? [String: Any] ?? [:]
        let p = d["permissions"] as? [String: [String: Any]] ?? [:]
        return .init(accessibility: p["accessibility"]?["state"] as? String == "granted",
                     screenRecording: p["screen_recording"]?["state"] as? String == "granted",
                     automation: p["automation"]?["state"] as? String == "granted")
    }
}
