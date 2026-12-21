import SwiftUI
import AppKit
import UserNotifications

@main struct MuseLinkApp {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--verify-desktop") {
            let result = AgentGatewayClient.forward(.init(kind: .verify, arguments: [], controllerAddress: ProcessInfo.processInfo.environment["SSH_CONNECTION"]?.split(separator: " ").first.map(String.init)))
            print(result.output)
            exit(result.status)
        }
        if let marker = args.firstIndex(of: "--remote-agent") {
            let arguments = Array(args.dropFirst(marker + 1))
            let result = AgentGatewayClient.forward(.init(kind: .agent, arguments: arguments, controllerAddress: ProcessInfo.processInfo.environment["SSH_CONNECTION"]?.split(separator: " ").first.map(String.init)))
            print(result.output, terminator: result.output.hasSuffix("\n") || result.output.isEmpty ? "" : "\n")
            exit(result.status)
        }
        if args.contains("--install-agent") {
            let semaphore = DispatchSemaphore(value: 0)
            let result = InstallExitCode()
            Task.detached {
                do { try await ToolInstaller.installAgent(); print("Verified agent-desktop v1.4.0 installed at \(AppPaths.agent)") }
                catch { fputs(error.localizedDescription + "\n", stderr); result.value = 1 }
                semaphore.signal()
            }
            semaphore.wait(); exit(result.value)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var model: AppModel!
    var window: NSWindow!
    var verification: NSWindow?
    var statusItem: NSStatusItem!
    private var gateway: AgentGatewayServer?
    /// The supplied template artwork remains visible at all times. An alert
    /// badge is overlaid when a required service or setup item is unhealthy.
    private var statusIcon: NSImage?
    private var warningBadgeView: StatusWarningBadgeView?
    var counter = 0
    var counterLabel: NSTextField?
    func applicationDidFinishLaunching(_ notification: Notification) {
        model = AppModel()
        NSApp.setActivationPolicy(model.showDockIcon ? .regular : .accessory)
        installApplicationMenu()
        let view = MainView().environmentObject(model)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 780), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "MuseLinkMac"; window.titlebarAppearsTransparent = true; window.isReleasedWhenClosed = false; window.setFrameAutosaveName("MuseLinkMainWindow")
        window.contentView = NSHostingView(rootView: view); window.center()
        statusItem = NSStatusBar.system.statusItem(withLength: 30)
        loadStatusIcon()
        model.onStateChange = { [weak self] in self?.updateMenu() }
        UNUserNotificationCenter.current().delegate = self
        gateway = AgentGatewayServer()
        do { try gateway?.start(model: model) }
        catch { model.log("Controller", "Local control gateway failed to start: \(error.localizedDescription)") }
        updateMenu(); model.start()
        if !CommandLine.arguments.contains("--background") { showMain() }
        if CommandLine.arguments.contains("--verification-window") { showVerification() }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { gateway?.stop() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showMain(); return true }
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == "muselinkmac" && $0.host == "verification" }) { showVerification() }
    }
    @objc func showMain() { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    @objc func setup() { model.showWizard = true; showMain() }
    @objc func refresh() { Task { await model.refresh() } }
    @objc func reconnect() { Task { await model.connect(true) } }
    @objc func toggleControllerAccess() { model.setControllerAccess(!model.controllerConnected) }
    @objc func copyConnection() { model.copyCommand() }
    @objc func quit() { NSApp.terminate(nil) }
    func updateMenu() {
        updateStatusIcon()
        installApplicationMenu()
        statusItem.button?.toolTip = "MuseLinkMac · Tailscale / SSH / agent-desktop"
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector? = nil) { let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item) }
        add("MuseLinkMac", #selector(showMain)); menu.addItem(.separator())
        for (name, h) in [("Tailscale", model.tailscale), ("SSH", model.ssh), ("agent-desktop", model.agent)] { add("\(h.healthy ? "●" : "○") \(name) · \(model.t(h.detail))") }
        if !model.config.tailscaleIP.isEmpty { add(model.config.tailscaleIP) }
        menu.addItem(.separator())
        menu.addItem(.separator())
        let controlItem = NSMenuItem(title: model.t(model.controllerConnected ? "Stop controller connection" : "Start controller connection"), action: #selector(toggleControllerAccess), keyEquivalent: "")
        controlItem.target = self
        menu.addItem(controlItem)
        add(model.t("Open main window"), #selector(showMain)); add(model.t("Open setup guide"), #selector(setup)); add(model.t("Reconnect Tailscale"), #selector(reconnect)); add(model.t("Recheck"), #selector(refresh)); add(model.t("Copy command"), #selector(copyConnection)); menu.addItem(.separator()); add(model.t("Quit MuseLinkMac"), #selector(quit))
        statusItem.menu = menu
    }

    private func installApplicationMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.title = "MuseLinkMac"
        let submenu = NSMenu()
        let quitItem = NSMenuItem(title: "Quit MuseLinkMac", action: #selector(quit), keyEquivalent: model.showDockIcon ? "q" : "")
        quitItem.target = self
        if model.showDockIcon { quitItem.keyEquivalentModifierMask = [.command] }
        submenu.addItem(quitItem)
        appItem.submenu = submenu
        main.addItem(appItem)
        NSApp.mainMenu = main
    }

    /// Load 22pt artwork from the high-resolution source. Template
    /// rendering lets macOS keep the supplied silhouette legible in light and
    /// dark menu bars and when its menu is selected.
    private func loadStatusIcon() {
        let image = NSImage(size: NSSize(width: 22, height: 22))
        for name in ["menubar-icon-master", "menubar-icon-40", "menubar-icon-36"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "MenuBarIcon"),
                  let data = try? Data(contentsOf: url),
                  let representation = NSBitmapImageRep(data: data) else { continue }
            representation.size = image.size
            image.addRepresentation(representation)
        }
        if image.representations.isEmpty,
           let url = Bundle.main.url(forResource: "menubar-icon-master", withExtension: "png", subdirectory: "MenuBarIcon"),
           let data = try? Data(contentsOf: url),
           let representation = NSBitmapImageRep(data: data) {
            representation.size = image.size
            image.addRepresentation(representation)
        }
        if !image.representations.isEmpty {
            image.isTemplate = true
            statusIcon = image
        }
    }

    /// A missing key, unavailable service, or incomplete local setup is an
    /// actionable fault. Keep the logo continuously visible, with a red alert
    /// badge until every required piece is healthy.
    private var statusIsHealthy: Bool {
        model.ready && model.authKeySaved && !model.config.publicKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func updateStatusIcon() {
        applyStatusIcon()
    }

    private func applyStatusIcon() {
        guard let button = statusItem?.button else { return }
        button.image = statusIcon
        button.imageScaling = .scaleProportionallyDown
        button.imagePosition = .imageOnly
        if warningBadgeView == nil {
            let badge = StatusWarningBadgeView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
            badge.autoresizingMask = [.minXMargin, .minYMargin]
            button.addSubview(badge)
            warningBadgeView = badge
        }
        warningBadgeView?.frame.origin = NSPoint(x: button.bounds.width - 10, y: 0)
        warningBadgeView?.isHidden = statusIsHealthy
    }
    func showVerification() {
        if let verification { verification.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 190), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "MuseLinkMac Verification"; w.isReleasedWhenClosed = false
        let label = NSTextField(labelWithString: "MuseLink verification counter: 0")
        label.setAccessibilityIdentifier("muselink-verification-counter")
        label.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        counterLabel = label
        let button = NSButton(title: "MuseLink Verification +1", target: self, action: #selector(increment))
        button.bezelStyle = .rounded; button.setAccessibilityIdentifier("muselink-verification-increment")
        let stack = NSStackView(views: [label, button]); stack.orientation = .vertical; stack.spacing = 24; stack.translatesAutoresizingMaskIntoConstraints = false
        w.contentView?.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: w.contentView!.centerXAnchor), stack.centerYAnchor.constraint(equalTo: w.contentView!.centerYAnchor)])
        verification = w; w.center(); w.makeKeyAndOrderFront(nil)
    }
    @objc func increment() { counter += 1; counterLabel?.stringValue = "MuseLink verification counter: \(counter)" }
}

/// Small, full-color badge drawn separately from the template logo so its red
/// remains visible in both light and dark menu bars.
private final class StatusWarningBadgeView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setFillColor(NSColor(calibratedRed: 1, green: 0.23, blue: 0.19, alpha: 1).cgColor)
        context.fillEllipse(in: bounds.insetBy(dx: 0.3, dy: 0.3))
        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(1.25)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: bounds.midX, y: 6.7))
        context.addLine(to: CGPoint(x: bounds.midX, y: 3.6))
        context.strokePath()
        context.setFillColor(NSColor.white.cgColor)
        context.fillEllipse(in: CGRect(x: bounds.midX - 0.7, y: 1.8, width: 1.4, height: 1.4))
        context.restoreGState()
    }

    // Let the status button receive clicks through the overlay.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class InstallExitCode: @unchecked Sendable { var value: Int32 = 0 }
