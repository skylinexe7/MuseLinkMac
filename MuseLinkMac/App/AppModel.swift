import AppKit
import SwiftUI
import UserNotifications
import ServiceManagement
import IOKit.pwr_mgt

@MainActor final class AppModel: ObservableObject {
    @Published var config: AppConfig
    @Published var tailscale = ServiceHealth()
    @Published var ssh = ServiceHealth()
    @Published var agent = ServiceHealth()
    @Published var permissions = AgentPermissions(accessibility: false, screenRecording: false, automation: false)
    @Published var route = "No active peer"
    @Published var detectedIP = ""
    @Published var detectedDNS = ""
    @Published var detectedTailscalePath = ""
    @Published var agentInstallations: [AgentInstallation] = []
    @Published var records: [CheckRecord]
    @Published var logs: [LogEntry]
    @Published var checking = false
    @Published var busy = false
    @Published var message = ""
    @Published var showWizard = false
    @Published var networkSheet = false
    @Published var lastCheck: Date?
    @Published var latency: Double?
    @Published var latencySamples: [LatencySample] = []
    @Published var lastControllerActivity: Date?
    @Published var controllerAddress = ""
    @Published var controllerAccessEnabled = true
    @Published var showDockIcon = false
    @Published var overallSince: Date?
    @Published var authKeySaved = false
    @Published var loginEnabled = false
    @Published var screenLocked = false
    var onStateChange: (() -> Void)?
    var timer: Timer?
    var latencyTimer: Timer?
    var assertion: IOPMAssertionID = 0
    var hasRefreshed = false

    init() {
        config = AppPaths.read(AppConfig.self, file: "config.json") ?? AppConfig()
        records = AppPaths.read([CheckRecord].self, file: "connections.json") ?? []
        logs = AppPaths.read([LogEntry].self, file: "logs.json") ?? []
        lastControllerActivity = AppPaths.read(Date.self, file: "last-controller-activity.json")
        controllerAccessEnabled = AppPaths.read(Bool.self, file: "controller-access-enabled.json") ?? true
        showDockIcon = AppPaths.read(Bool.self, file: "show-dock-icon.json") ?? false
        // Query Keychain only after a deliberate user action, avoiding a startup unlock prompt.
        authKeySaved = config.authKeyStored
        loginEnabled = SMAppService.mainApp.status == .enabled
        showWizard = !config.completedSetup
        applyLanguage()
        if config.keepAwake { setAwake(true) }
    }
    var zh: Bool { config.language == "zh-Hans" || (config.language == "system" && Locale.preferredLanguages.first?.hasPrefix("zh") == true) }
    func t(_ key: String) -> String { L10n.text(key, chinese: zh) }
    var ready: Bool { tailscale.healthy && ssh.healthy && agent.healthy }
    var controllerConnected: Bool {
        guard controllerAccessEnabled, let lastControllerActivity else { return false }
        return Date().timeIntervalSince(lastControllerActivity) < 90
    }
    var canFinish: Bool { ready && config.confirmedNetwork && config.confirmedTailscaleStartup && config.confirmedAwake && !screenLocked && authKeySaved && !config.publicKey.isEmpty }
    /// Standalone, Homebrew and App Store Tailscale clients expose the CLI in
    /// different places.  PATH is checked first, then all documented macOS
    /// locations; the first candidate that returns parseable JSON wins.
    var tailscaleCandidates: [String] {
        let pathEntries = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":").map(String.init).filter { !$0.isEmpty }
        let pathCandidates = pathEntries.map { URL(fileURLWithPath: $0).appendingPathComponent("tailscale").path }
        let fixed = [
            "/usr/local/bin/tailscale",
            "/opt/homebrew/bin/tailscale",
            "/opt/local/bin/tailscale",
            "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
            "/Applications/Tailscale.app/Contents/MacOS/tailscale"
        ]
        var result: [String] = []
        for path in pathCandidates + fixed where !result.contains(path) { result.append(path) }
        return result
    }
    var tailscalePath: String? {
        if !detectedTailscalePath.isEmpty, FileManager.default.isExecutableFile(atPath: detectedTailscalePath) { return detectedTailscalePath }
        return tailscaleCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }
    func tailscaleEnvironment(for path: String) -> [String: String] {
        path.contains("Tailscale.app/Contents/MacOS") ? ["TAILSCALE_BE_CLI": "1"] : [:]
    }
    var hasAgent: Bool { FileManager.default.isExecutableFile(atPath: AppPaths.agent) }
    var agentPrincipalPath: String { FileManager.default.isExecutableFile(atPath: AppPaths.canonicalAgent) ? AppPaths.canonicalAgent : AppPaths.agent }
    var duplicateAgents: [AgentInstallation] { agentInstallations.filter { $0.path != agentPrincipalPath } }
    func start() {
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in guard let model = self else { return }; Task { @MainActor in await model.refresh() } }
        latencyTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in guard let model = self else { return }; Task { @MainActor in await model.sampleControllerLatency() } }
    }
    func applyLanguage() { onStateChange?() }
    func saveBasic() throws { try AppPaths.write(config, file: "config.json") }
    func log(_ source: String, _ text: String) {
        logs.append(LogEntry(source: source, message: Redaction.clean(text)))
        if logs.count > 1500 { logs.removeFirst(logs.count - 1500) }
        try? AppPaths.write(logs, file: "logs.json")
    }
    func record(_ operation: String, _ result: CommandResult) {
        let output = Redaction.clean(result.output + (result.timedOut ? "\nTimed out" : ""))
        records.append(.init(operation: operation, success: result.succeeded, output: output))
        if records.count > 500 { records.removeFirst(records.count - 500) }
        try? AppPaths.write(records, file: "connections.json")
        log(operation, output)
    }
    func setControllerAccess(_ enabled: Bool) {
        controllerAccessEnabled = enabled
        try? AppPaths.write(enabled, file: "controller-access-enabled.json")
        log("Controller", enabled ? "Muse controller access resumed" : "Muse controller access paused")
        onStateChange?()
    }
    func setDockVisible(_ enabled: Bool) {
        showDockIcon = enabled
        try? AppPaths.write(enabled, file: "show-dock-icon.json")
        NSApp.setActivationPolicy(enabled ? .regular : .accessory)
        if enabled { NSApp.activate(ignoringOtherApps: true) }
        log("App", enabled ? "Dock icon and Cmd+Q enabled" : "Menu-bar-only mode enabled")
        onStateChange?()
    }
    func acceptControllerActivity(address: String?, operation: String, result: CommandResult) {
        let now = Date()
        lastControllerActivity = now
        try? AppPaths.write(now, file: "last-controller-activity.json")
        if let address, Validation.ip(address) { controllerAddress = address }
        let label = Redaction.clean(operation)
        let detail = "Muse controller · \(label) · \(result.succeeded ? "success" : "failed")"
        log("Controller", detail)
        // Never persist remote agent output here: snapshots can contain private screen content.
        records.append(.init(operation: "Muse: \(label)", success: result.succeeded,
                             output: result.succeeded ? "Remote command completed." : String(result.output.prefix(500))))
        if records.count > 500 { records.removeFirst(records.count - 500) }
        try? AppPaths.write(records, file: "connections.json")
        onStateChange?()
    }
    func handleRemoteRequest(_ request: AgentRPCRequest) async -> AgentRPCResponse {
        guard controllerAccessEnabled else {
            let denied = CommandResult(status: 1, output: "Muse controller access is paused in MuseLinkMac.\n", timedOut: false)
            acceptControllerActivity(address: request.controllerAddress, operation: "paused request", result: denied)
            return .init(status: denied.status, output: denied.output)
        }
        let operation: String
        let result: CommandResult
        switch request.kind {
        case .agent:
            if let reason = AgentCommandPolicy.validate(request.arguments) {
                result = .init(status: 2, output: reason + "\n", timedOut: false)
                operation = request.arguments.first ?? "unknown"
            } else {
                operation = request.arguments.joined(separator: " ")
                result = await ProcessRunner.run(AppPaths.agent, request.arguments, timeout: 45, environment: AppPaths.agentEnvironment)
            }
        case .verify:
            operation = "desktop verification"
            result = await Task.detached {
                DesktopVerifier.run(agentPath: AppPaths.agent, appPath: Bundle.main.bundlePath, environment: AppPaths.agentEnvironment)
            }.value
        }
        acceptControllerActivity(address: request.controllerAddress, operation: operation, result: result)
        return .init(status: result.status, output: result.output)
    }
    func sampleControllerLatency() async {
        let wasConnected = controllerConnected
        guard controllerAccessEnabled, controllerConnected,
              !controllerAddress.isEmpty, Validation.ip(controllerAddress), let path = tailscalePath else {
            appendLatency(nil)
            if wasConnected != controllerConnected { onStateChange?() }
            return
        }
        let result = await ProcessRunner.run(path, ["ping", "--c=1", "--timeout=3s", controllerAddress], timeout: 4,
                                             environment: tailscaleEnvironment(for: path))
        guard result.succeeded,
              let match = result.output.range(of: #"\bin\s+([0-9]+(?:\.[0-9]+)?)\s*ms\b"#, options: .regularExpression) else {
            appendLatency(nil)
            if wasConnected != controllerConnected { onStateChange?() }
            return
        }
        let text = String(result.output[match])
        let number = text.replacingOccurrences(of: #"[^0-9.]"#, with: "", options: .regularExpression)
        appendLatency(Double(number))
        if wasConnected != controllerConnected { onStateChange?() }
    }
    private func appendLatency(_ value: Double?) {
        latencySamples.append(.init(milliseconds: value))
        if latencySamples.count > 90 { latencySamples.removeFirst(latencySamples.count - 90) }
        latency = value
    }
    private func tailscaleDetail(_ status: TailscaleStatus) -> (Bool, String) {
        guard status.backendState == "Running" else {
            if status.backendState.localizedCaseInsensitiveContains("login") || status.backendState == "NeedsLogin" {
                return (false, "Tailscale installed but not logged in")
            }
            return (false, "Tailscale installed but not running")
        }
        guard status.selfPresent else { return (false, "Tailscale connected but local data is unavailable") }
        guard status.running else { return (false, "Tailscale connected but local data is unavailable") }
        guard !status.ip.isEmpty else { return (false, "Tailscale connected but IP is unavailable") }
        guard !status.dns.isEmpty else { return (false, "Tailscale connected but MagicDNS is unavailable") }
        return (status.running, "Connected")
    }
    func refresh() async {
        guard !checking else { return }; checking = true
        defer { checking = false; lastCheck = Date(); onStateChange?() }
        let oldTS = tailscale.healthy; let oldAgent = agent.healthy
        var tailscaleResult: CommandResult?
        var tailscaleStatus: TailscaleStatus?
        for path in tailscaleCandidates where FileManager.default.isExecutableFile(atPath: path) {
            let r = await ProcessRunner.run(path, ["status", "--json"], environment: tailscaleEnvironment(for: path))
            tailscaleResult = r
            if let s = try? TailscaleStatus.parse(Data(r.output.utf8)) {
                detectedTailscalePath = path
                tailscaleStatus = s
                break
            }
        }
        if let s = tailscaleStatus {
            detectedIP = s.ip; detectedDNS = s.dns; route = s.route
            let result = tailscaleDetail(s)
            tailscale.update(result.0, result.1)
            if !config.confirmedNetwork {
                if !s.ip.isEmpty { config.tailscaleIP = s.ip }
                if !s.dns.isEmpty { config.magicDNS = s.dns }
            }
        } else if tailscaleResult != nil {
            tailscale.update(false, "Tailscale installed but its CLI could not be read; open Tailscale and enable CLI integration")
            route = "No active peer"
        } else {
            detectedTailscalePath = ""
            tailscale.update(false, "Tailscale is not installed; install the official client")
            route = "No active peer"
        }
        if !hasRefreshed || oldTS != tailscale.healthy { log("Tailscale", tailscaleResult?.output ?? "No Tailscale CLI candidate found") }
        let listening: Bool
        if Validation.ip(config.tailscaleIP) {
            let probe = await ProcessRunner.run("/usr/bin/ssh-keyscan", ["-T", "3", "-p", String(config.sshPort), config.tailscaleIP], timeout: 5)
            listening = probe.succeeded && probe.output.contains("ssh-")
        } else {
            listening = false
        }
        ssh.update(listening, listening ? "SSH responds locally; verify from controller" : "Enable Remote Login and check port")
        agentInstallations = scanAgentInstallations()
        if hasAgent {
            let r = await ProcessRunner.run(AppPaths.agent, ["status"], environment: AppPaths.agentEnvironment)
            permissions = AgentPermissions.parse(Data(r.output.utf8))
            let root = (try? JSONSerialization.jsonObject(with: Data(r.output.utf8))) as? [String: Any]
            agent.update(r.succeeded && root?["ok"] as? Bool == true && permissions.allGranted,
                         permissions.allGranted ? "All required permissions granted; verify from controller" : "Grant Accessibility, Screen Recording, and Automation")
            if !hasRefreshed || oldAgent != agent.healthy { log("agent-desktop", r.output) }
        } else { agent.update(false, "agent-desktop is not installed; install one verified copy") }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        screenLocked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        if ready { if overallSince == nil { overallSince = Date() } } else { overallSince = nil }
        if hasRefreshed {
            if oldTS && !tailscale.healthy { notify("Tailscale disconnected") }
            if oldAgent && !agent.healthy { notify("agent-desktop unavailable") }
        }
        hasRefreshed = true
    }
    /// Look only in known install/download locations (never the whole disk)
    /// so the duplicate check is fast and predictable.  The path shown in
    /// the UI is the exact binary used for the permission probe.
    private func scanAgentInstallations() -> [AgentInstallation] {
        let fm = FileManager.default
        var paths = Set<String>()
        func add(_ path: String) { if !path.isEmpty { paths.insert(URL(fileURLWithPath: path).standardizedFileURL.path) } }
        add(AppPaths.canonicalAgent); add(AppPaths.supportTools.appendingPathComponent("agent-desktop").path)
        add("/usr/local/bin/agent-desktop"); add("/opt/homebrew/bin/agent-desktop")
        let home = fm.homeDirectoryForCurrentUser
        add(home.appendingPathComponent("Downloads/agent-desktop").path)
        for directory in [home.appendingPathComponent("Downloads"), home.appendingPathComponent("Library/Application Support/MuseLinkMac")] {
            guard let e = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in e where url.lastPathComponent == "agent-desktop" { add(url.path) }
        }
        // Spotlight is the only practical full-disk lookup on macOS: unlike a
        // raw root enumerator it respects protected directories and returns
        // quickly.  The known locations above are still checked when indexing
        // is disabled.
        let indexed = ProcessRunner.sync("/usr/bin/mdfind", ["-onlyin", "/", "kMDItemFSName == 'agent-desktop'"], timeout: 5)
        if indexed.succeeded {
            for path in indexed.output.split(whereSeparator: \.isNewline).map(String.init) { add(path) }
        }
        return paths.sorted().compactMap { path in
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  attrs[.type] as? FileAttributeType == .typeRegular else { return nil }
            let executable = fm.isExecutableFile(atPath: path)
            let version: String
            if executable {
                let r = ProcessRunner.sync(path, ["version"], timeout: 2, environment: AppPaths.agentEnvironment)
                version = r.output.split(whereSeparator: \.isNewline).first.map(String.init) ?? (r.succeeded ? "version reported no text" : "version check failed")
            } else { version = "not executable" }
            return AgentInstallation(path: path, version: version, canonical: path == AppPaths.canonicalAgent)
        }
    }
    func cleanupDuplicateAgents() -> Int {
        let fm = FileManager.default
        let principal = agentPrincipalPath
        var removed = 0
        for installation in duplicateAgents {
            guard installation.path != principal,
                  URL(fileURLWithPath: installation.path).lastPathComponent == "agent-desktop",
                  let attrs = try? fm.attributesOfItem(atPath: installation.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else { continue }
            do { try fm.removeItem(atPath: installation.path); removed += 1 }
            catch { log("agent-desktop", "Could not remove duplicate \(installation.path): \(error.localizedDescription)") }
        }
        agentInstallations = scanAgentInstallations()
        return removed
    }
    func notify(_ key: String) {
        let content = UNMutableNotificationContent(); content.title = "MuseLinkMac"; content.body = t(key); content.sound = .default
        UNUserNotificationCenter.current().add(.init(identifier: key, content: content, trigger: nil))
    }
    func enableNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    func open(_ url: String) { if let u = URL(string: url) { NSWorkspace.shared.open(u) } }
    func copyCommand() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(config.sshCommand, forType: .string) }
    func connect(_ connected: Bool) async {
        guard let path = tailscalePath else { open("https://tailscale.com/download/mac"); return }
        busy = true; defer { busy = false }
        if connected { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Tailscale.app")) }
        let r = await ProcessRunner.run(path, connected ? ["up"] : ["down"], timeout: 15, environment: tailscaleEnvironment(for: path))
        record("Tailscale", r)
        if !r.succeeded { message = t("Open Tailscale and log in") }
        await refresh()
    }
    func logout() async {
        let alert = NSAlert(); alert.messageText = t("Log out of Tailscale?"); alert.informativeText = t("Remote access will stop until you log in again."); alert.addButton(withTitle: t("Log out")); alert.addButton(withTitle: t("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, let path = tailscalePath else { return }
        busy = true; defer { busy = false }
        let r = await ProcessRunner.run(path, ["logout"], environment: tailscaleEnvironment(for: path)); record("Tailscale", r); await refresh()
    }
    func installAgent() async {
        busy = true; defer { busy = false }
        do { try await ToolInstaller.installAgent(); log("agent-desktop", "Installed verified v1.4.0 archive at \(AppPaths.agent)"); await refresh() }
        catch { message = t(error.localizedDescription); log("agent-desktop", error.localizedDescription) }
    }
    func installTailscale() async {
        busy = true; defer { busy = false }
        do {
            let url = try await ToolInstaller.download(.tailscale)
            log("Tailscale", "Official Universal installer SHA-256 verified")
            NSWorkspace.shared.open(url)
            message = t("Complete the official installer, then open Tailscale and log in.")
        } catch { message = t(error.localizedDescription); log("Tailscale", error.localizedDescription) }
    }
    func saveAuthKey(_ key: String) {
        do { try KeychainStore.save(key.trimmingCharacters(in: .whitespacesAndNewlines)); authKeySaved = true; config.authKeyStored = true; try saveBasic(); message = t("Auth key saved in Keychain.") }
        catch { message = t(error.localizedDescription) }
        onStateChange?()
    }
    func saveConfiguration(publicKey: String) {
        do {
            var candidate = config
            if !publicKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { candidate.publicKey = try Validation.publicKey(publicKey) }
            try Validation.config(candidate)
            guard candidate.sshUser == NSUserName() else { throw InputError.invalid("Use the current macOS account to install authorized_keys. Sign in as the intended user first.") }
            if !candidate.publicKey.isEmpty {
                // ssh-keygen validates the complete binary structure before modifying authorized_keys.
                try AppPaths.prepare(AppPaths.root)
                let temp = AppPaths.root.appendingPathComponent("public-key-check.pub")
                defer { try? FileManager.default.removeItem(at: temp) }
                try Data(candidate.publicKey.utf8).write(to: temp, options: .atomic)
                let r = ProcessRunner.sync("/usr/bin/ssh-keygen", ["-l", "-f", temp.path])
                guard r.succeeded else { throw InputError.invalid("Invalid SSH public key.") }
                try AuthorizedKeys.install(candidate.publicKey)
            }
            config = candidate; try saveBasic(); onStateChange?()
            message = t("Saved. App changes apply immediately; no restart required. Changing this port does not reconfigure macOS sshd.")
            Task { await refresh() }
        } catch { message = t(error.localizedDescription) }
    }
    func saveNetwork() -> Bool {
        guard Validation.ip(config.tailscaleIP), Validation.dns(config.magicDNS) else { message = t("Check the Tailscale IP and full MagicDNS name."); return false }
        config.confirmedNetwork = true
        do { try saveBasic(); return true } catch { message = error.localizedDescription; return false }
    }
    func exportControllerGuide() {
        guard let source = Bundle.main.url(forResource: "ForAgent", withExtension: "md") else {
            message = t("ForAgent.md is missing from the app. Please reinstall MuseLinkMac.")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md")!]
        panel.nameFieldStringValue = "ForAgent.md"
        panel.message = t("Send ForAgent.md to Muse to configure the Muse controller.")
        panel.begin { [weak self] response in
            guard response == .OK, let destination = panel.url else { return }
            do {
                try Data(contentsOf: source).write(to: destination, options: .atomic)
            } catch {
                guard let self else { return }
                self.message = self.t(error.localizedDescription)
            }
        }
    }
    func exportMarkdown() {
        do {
            let key = try KeychainStore.load()
            let output = try ConnectionExport.render(config: config, authKey: key, chinese: zh, appPath: Bundle.main.bundlePath)
            let panel = NSSavePanel(); panel.allowedContentTypes = [.init(filenameExtension: "md")!]; panel.nameFieldStringValue = zh ? "MuseLinkMac-连接信息.md" : "MuseLinkMac-Connection.md"; panel.message = t("Contains your auth key. Save privately and send only to your controller.")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try Data(output.utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            message = t("Connection file exported. Keep it private.")
        } catch { message = t(error.localizedDescription) }
    }
    func verifySSH() async {
        guard Validation.ip(config.tailscaleIP), Validation.user(config.sshUser) else { message = t("Check the Tailscale IP and full MagicDNS name."); return }
        busy = true; defer { busy = false }
        let r = await ProcessRunner.run("/usr/bin/ssh-keyscan", ["-T", "5", "-p", String(config.sshPort), config.tailscaleIP], timeout: 8)
        record("SSH protocol probe (local)", r)
        message = t(r.succeeded ? "SSH responds locally; verify from controller" : "Enable Remote Login and check port")
    }
    func verifyDesktop() async {
        busy = true; defer { busy = false }
        let r = await Task.detached { DesktopVerifier.run() }.value
        record("agent-desktop snapshot → click → snapshot", r)
        message = t(r.succeeded ? "Desktop verification passed." : "Desktop verification failed. See Connections for output.")
    }
    func setLogin(_ enabled: Bool) {
        do { if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; loginEnabled = SMAppService.mainApp.status == .enabled }
        catch { loginEnabled = SMAppService.mainApp.status == .enabled; message = t(error.localizedDescription) }
    }
    func setAwake(_ enabled: Bool) {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        if enabled {
            let code = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "MuseLinkMac remote desktop" as CFString, &assertion)
            if code != kIOReturnSuccess { config.keepAwake = false; message = t("Could not keep the display awake."); return }
        }
        config.keepAwake = enabled; try? saveBasic()
    }
    func finishSetup() {
        guard canFinish else { message = t("Complete all checks before finishing."); return }
        config.completedSetup = true; try? saveBasic(); showWizard = false; enableNotifications()
    }
}
