import Foundation
import CryptoKit

struct DownloadArtifact {
    let url: URL
    let sha256: String
    static let tailscale = DownloadArtifact(url: URL(string: "https://pkgs.tailscale.com/stable/Tailscale-1.106.4-macos.pkg")!, sha256: "0e8ab6ee2a00ac3263e3b8fd4aa4e37fac2dda0ebf4989b69e3daf2e16518c12")
    static var agent: DownloadArtifact {
        #if arch(arm64)
        let arch = "aarch64"; let sha = "39f611c44c6e1b3619356bc081f535030b3e096df7e8a39994eb9667417a6fb2"
        #else
        let arch = "x86_64"; let sha = "4ebddfbb7f0bb46d6ae08a46f30a02a14943cef0a6bbdefcc5aa9508018c59f6"
        #endif
        return DownloadArtifact(url: URL(string: "https://github.com/vercel-labs/agent-desktop/releases/download/v1.4.0/agent-desktop-v1.4.0-\(arch)-apple-darwin.tar.gz")!, sha256: sha)
    }
}

enum ToolInstaller {
    static func download(_ artifact: DownloadArtifact) async throws -> URL {
        let dir = AppPaths.root.appendingPathComponent("downloads")
        try AppPaths.prepare(dir)
        let request = URLRequest(url: artifact.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 180)
        let (temp, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw InputError.invalid("Official download failed. Check the network and retry.") }
        let data = try Data(contentsOf: temp, options: .mappedIfSafe)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == artifact.sha256 else { throw InputError.invalid("SHA-256 mismatch. Download discarded; do not run this file.") }
        let dest = dir.appendingPathComponent(artifact.url.lastPathComponent)
        try data.write(to: dest, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)
        return dest
    }
    static func installAgent() async throws {
        let archive = try await download(.agent)
        let staging = AppPaths.root.appendingPathComponent("tools/.agent-\(UUID().uuidString)")
        try AppPaths.prepare(staging)
        let list = await ProcessRunner.run("/usr/bin/tar", ["-tzf", archive.path])
        let names = Set(list.output.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.hasPrefix("tar:") })
        guard list.succeeded, names == Set(["agent-desktop", "agent-desktop-macos-helper"]) else { throw InputError.invalid("Unexpected archive contents. Installation stopped.") }
        let extract = await ProcessRunner.run("/usr/bin/tar", ["-xzf", archive.path, "-C", staging.path])
        guard extract.succeeded else { throw InputError.invalid(extract.output) }
        for name in names {
            let path = staging.appendingPathComponent(name).path
            let a = try FileManager.default.attributesOfItem(atPath: path)
            guard a[.type] as? FileAttributeType == .typeRegular else { throw InputError.invalid("Unexpected archive contents. Installation stopped.") }
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        }
        let version = await ProcessRunner.run(staging.appendingPathComponent("agent-desktop").path, ["version"], environment: AppPaths.agentEnvironment)
        guard version.succeeded, version.output.contains("1.4.0") else { throw InputError.invalid("agent-desktop version check failed.") }
        let fm = FileManager.default
        defer { if fm.fileExists(atPath: staging.path) { try? fm.removeItem(at: staging) } }
        // Prefer the fixed path inside the app bundle.  An app copied to a
        // read-only/root-owned Applications directory cannot be updated in
        // place, so fall back to the legacy per-user location rather than
        // silently creating another random copy.
        let destination = writableBundleTools() ? AppPaths.bundledTools : AppPaths.supportTools
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let previous = destination.deletingLastPathComponent().appendingPathComponent(destination.lastPathComponent + ".previous")
        if fm.fileExists(atPath: previous.path) { try fm.removeItem(at: previous) }
        if fm.fileExists(atPath: destination.path) { try fm.moveItem(at: destination, to: previous) }
        do { try fm.moveItem(at: staging, to: destination) }
        catch { if fm.fileExists(atPath: previous.path) { try? fm.moveItem(at: previous, to: destination) }; throw error }
    }

    private static func writableBundleTools() -> Bool {
        let fm = FileManager.default
        let parent = AppPaths.bundledTools.deletingLastPathComponent()
        if fm.fileExists(atPath: parent.path) {
            guard let attrs = try? fm.attributesOfItem(atPath: parent.path),
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else { return false }
            return fm.isWritableFile(atPath: parent.path)
        }
        let bundleParent = parent.deletingLastPathComponent()
        return fm.isWritableFile(atPath: bundleParent.path)
    }
}
