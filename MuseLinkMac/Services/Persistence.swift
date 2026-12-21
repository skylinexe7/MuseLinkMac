import Foundation
import Security
import Darwin

struct AppPaths {
    static var root: URL {
        if let override = ProcessInfo.processInfo.environment["MUSELINK_DATA_DIR"] { return URL(fileURLWithPath: override) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MuseLinkMac", isDirectory: true)
    }
    /// The release bundle is the single source of truth.  The Application
    /// Support path is retained only for development/upgrade compatibility;
    /// a shipped app always prefers the helper inside its own bundle.
    static var bundledTools: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
    }
    static var bundledAgent: String { bundledTools.appendingPathComponent("agent-desktop").path }
    static var supportTools: URL { root.appendingPathComponent("tools/agent-desktop", isDirectory: true) }
    static var tools: URL { FileManager.default.isExecutableFile(atPath: bundledAgent) ? bundledTools : supportTools }
    static var agent: String { tools.appendingPathComponent("agent-desktop").path }
    static var helper: String { tools.appendingPathComponent("agent-desktop-macos-helper").path }
    static var canonicalAgent: String { bundledAgent }
    static var agentEnvironment: [String: String] { ["AGENT_DESKTOP_HOME": root.appendingPathComponent("agent-state").path] }
    static func prepare(_ url: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            let a = try fm.attributesOfItem(atPath: url.path)
            guard a[.type] as? FileAttributeType == .typeDirectory, (a[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else { throw InputError.invalid("Unsafe data directory. Choose a directory owned by your account.") }
        } else { try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }
    static func write<T: Encodable>(_ value: T, file: String) throws {
        try prepare(root)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let target = root.appendingPathComponent(file)
        try encoder.encode(value).write(to: target, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }
    static func read<T: Decodable>(_ type: T.Type, file: String) -> T? {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: root.appendingPathComponent(file))).flatMap { try? decoder.decode(type, from: $0) }
    }
}

enum KeychainStore {
    private static let service = "com.skylinexe7.MuseLinkMac"
    static func load() throws -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: "tailscale-auth-key", kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = item as? Data else { throw InputError.invalid("Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? String(status))") }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func save(_ value: String) throws {
        guard Validation.authKey(value) else { throw InputError.invalid("Enter a valid key beginning with tskey-auth-.") }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "tailscale-auth-key"]
        let attrs: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = q.merging(attrs) { _, new in new }
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw InputError.invalid("Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? String(status))") }
    }
}

enum AuthorizedKeys {
    static func install(_ input: String, home: URL = FileManager.default.homeDirectoryForCurrentUser, backupRoot: URL = AppPaths.root.appendingPathComponent("backups")) throws {
        let key = try Validation.publicKey(input)
        let fm = FileManager.default
        let ssh = home.appendingPathComponent(".ssh", isDirectory: true)
        try AppPaths.prepare(ssh)
        let target = ssh.appendingPathComponent("authorized_keys")
        let lockPath = ssh.appendingPathComponent(".muselink.lock").path
        let lockFD = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lockFD >= 0 else { throw InputError.invalid("Cannot lock authorized_keys.") }
        defer { flock(lockFD, LOCK_UN); close(lockFD) }
        guard flock(lockFD, LOCK_EX) == 0 else { throw InputError.invalid("Cannot lock authorized_keys.") }
        var existing = ""
        if fm.fileExists(atPath: target.path) {
            let a = try fm.attributesOfItem(atPath: target.path)
            guard a[.type] as? FileAttributeType == .typeRegular, (a[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(), (a[.referenceCount] as? NSNumber)?.intValue == 1 else { throw InputError.invalid("authorized_keys must be a regular file owned by your account, without extra links.") }
            existing = try String(contentsOf: target, encoding: .utf8)
        }
        let identity = key.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator: " ")
        if existing.components(separatedBy: .newlines).contains(where: { $0.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator: " ") == identity }) { return }
        if fm.fileExists(atPath: target.path) {
            try AppPaths.prepare(backupRoot)
            let backup = backupRoot.appendingPathComponent("authorized_keys-\(UUID().uuidString)")
            try Data(existing.utf8).write(to: backup, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        }
        let output = existing + (existing.isEmpty || existing.hasSuffix("\n") ? "" : "\n") + key + "\n"
        try Data(output.utf8).write(to: target, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }
}
