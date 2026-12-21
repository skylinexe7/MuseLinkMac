import Foundation

/// Operates only the dedicated test window; it never guesses a ref or clicks a user's other apps.
enum DesktopVerifier {
    static func run(agentPath: String = AppPaths.agent,
                    appPath: String = Bundle.main.bundlePath,
                    environment: [String: String] = AppPaths.agentEnvironment) -> CommandResult {
        guard FileManager.default.isExecutableFile(atPath: agentPath) else { return .init(status: 1, output: "Install agent-desktop first.", timedOut: false) }
        var transcript = ""
        func execute(_ args: [String]) -> CommandResult {
            let r = ProcessRunner.sync(agentPath, args, timeout: 12, environment: environment)
            transcript += "$ agent-desktop " + args.map(shellQuote).joined(separator: " ") + "\n" + r.output + "\nexit: \(r.status)\n"
            return r
        }
        let status = execute(["status"])
        let permission = AgentPermissions.parse(Data(status.output.utf8))
        guard status.succeeded, permission.allGranted else {
            return .init(status: 1, output: transcript + "Grant the permissions required by agent-desktop to MuseLinkMac, then retry. The App now launches the helper through its local control path; do not grant TCC access to an SSH-launched helper.\n", timedOut: false)
        }
        let opened = ProcessRunner.sync("/usr/bin/open", ["-a", appPath, "muselinkmac://verification"])
        guard opened.succeeded else { return .init(status: 1, output: transcript + opened.output, timedOut: false) }
        let wait = execute(["wait", "--window", "MuseLinkMac Verification", "--app", "MuseLinkMac", "--timeout", "8000"])
        guard wait.succeeded else { return .init(status: 1, output: transcript, timedOut: wait.timedOut) }
        let windows = execute(["list-windows", "--app", "MuseLinkMac"])
        guard let window = dictionaries(windows.output).first(where: { ($0["title"] as? String) == "MuseLinkMac Verification" }),
              let wid = window["id"] ?? window["window_id"] else { return .init(status: 1, output: transcript + "Dedicated test window not found. No click was sent.\n", timedOut: false) }
        let windowID = String(describing: wid)
        let before = execute(["snapshot", "--app", "MuseLinkMac", "--window-id", windowID])
        guard before.succeeded, let count = counter(before.output),
              let button = dictionaries(before.output).first(where: { ($0["name"] as? String) == "MuseLink Verification +1" }),
              let ref = button["ref_id"] as? String, ref.hasPrefix("@"), ref.contains(":e") else {
            return .init(status: 1, output: transcript + "Test button/counter not present in snapshot. No click was sent.\n", timedOut: false)
        }
        let click = execute(["click", ref])
        // Even if a click reports failure, read once; never repeat an uncertain action.
        let after = execute(["snapshot", "--app", "MuseLinkMac", "--window-id", windowID])
        let ok = click.succeeded && after.succeeded && counter(after.output) == count + 1
        return .init(status: ok ? 0 : 1, output: transcript + (ok ? "VERIFIED: counter \(count) → \(count + 1)\n" : "NOT VERIFIED: inspect the actual command output above.\n"), timedOut: false)
    }
    private static func dictionaries(_ text: String) -> [[String: Any]] {
        guard let data = text.data(using: .utf8), let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        func walk(_ item: Any) -> [[String: Any]] {
            if let d = item as? [String: Any] { return [d] + d.values.flatMap(walk) }
            if let a = item as? [Any] { return a.flatMap(walk) }
            return []
        }
        return walk(root)
    }
    private static func counter(_ text: String) -> Int? {
        for d in dictionaries(text) {
            for key in ["name", "value", "text"] {
                if let s = d[key] as? String, s.hasPrefix("MuseLink verification counter: "), let n = Int(s.replacingOccurrences(of: "MuseLink verification counter: ", with: "")) { return n }
            }
        }
        return nil
    }
}
