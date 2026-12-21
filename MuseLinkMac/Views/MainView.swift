import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard", network = "Network", information = "Connection info", activities = "Activities", settings = "Settings"
    var id: String { rawValue }
    var icon: String { switch self { case .dashboard: return "square.grid.2x2"; case .network: return "network"; case .information: return "link"; case .activities: return "waveform.path.ecg"; case .settings: return "gearshape" } }
}
struct MainView: View {
    @EnvironmentObject var m: AppModel
    @State var page = Page.dashboard
    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) { Image(nsImage: NSImage(named: NSImage.Name("AppIcon")) ?? NSImage()).resizable().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 9)); if geo.size.width > 850 { Text("MuseLinkMac").font(.system(size: 17, weight: .bold)) } }.padding(.bottom, 30).padding(.top, 8)
                    ForEach(Page.allCases) { p in
                        Button { page = p } label: {
                            HStack(spacing: 12) { Image(systemName: p.icon).frame(width: 20); if geo.size.width > 850 { Text(m.t(p.rawValue)) }; Spacer(minLength: 0) }.font(.system(size: 13, weight: page == p ? .semibold : .regular)).padding(.horizontal, 12).padding(.vertical, 12).foregroundStyle(page == p ? Color.accentColor : Color.primary.opacity(0.65)).background(page == p ? Color.accentColor.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain).help(m.t(p.rawValue))
                    }
                    Spacer()
                    StatusPill(ok: m.ready, text: geo.size.width > 850 ? m.t(m.ready ? "Ready" : "Needs attention") : "")
                    if geo.size.width > 850 { Text("v1.2.0 · macOS").font(.caption2).foregroundStyle(.tertiary) }
                }.padding(18).frame(width: geo.size.width > 850 ? 210 : 72).background {
                    #if compiler(>=6.2)
                    if #available(macOS 26.0, *) {
                        Rectangle().fill(.clear).glassEffect(.regular, in: .rect)
                    } else {
                        Rectangle().fill(.ultraThinMaterial)
                    }
                    #else
                    Rectangle().fill(.ultraThinMaterial)
                    #endif
                }
                Rectangle().fill(Color.primary.opacity(0.05)).frame(width: 1)
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(m.t(page.rawValue)).font(.system(size: 26, weight: .bold))
                            Text(m.t("Your Mac. Connected to your agent.")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if page == .dashboard {
                            ControllerConnectionButton()
                        }
                        if m.checking || m.busy { ProgressView().controlSize(.small) }
                        Button { Task { await m.refresh() } } label: { Image(systemName: "arrow.clockwise") }.help(m.t("Refresh")).disabled(m.checking)
                    }.padding(26)
                    Group { switch page { case .dashboard: DashboardView(); case .network: NetworkView(); case .information: ConnectionInfoView(); case .activities: ActivitiesView(); case .settings: SettingsView() } }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }.background(Color(nsColor: .windowBackgroundColor))
            }
        }.frame(minWidth: 720, minHeight: 600)
        .sheet(isPresented: $m.showWizard) { WizardView().environmentObject(m) }
        .sheet(isPresented: $m.networkSheet) { NetworkConfirmationView().environmentObject(m) }
        .alert(m.t("MuseLinkMac"), isPresented: Binding(get: { !m.message.isEmpty }, set: { if !$0 { m.message = "" } })) { Button(m.t("OK")) { m.message = "" } } message: { Text(m.message) }
    }
}
struct ControllerConnectionButton: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        Button { m.setControllerAccess(!m.controllerConnected) } label: {
            Label(m.t(m.controllerConnected ? "Stop" : "Start"), systemImage: m.controllerConnected ? "stop.fill" : "play.fill")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(m.controllerConnected ? Color.red : Color.green, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).help(m.t(m.controllerConnected ? "Pause Muse controller access" : "Resume Muse controller access"))
    }
}
struct DashboardView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 20) {
                    Card(title: "") {
                        VStack(spacing: 20) {
                            ZStack { Circle().stroke(Color.primary.opacity(0.06), lineWidth: 12); Circle().trim(from: 0, to: m.ready ? 1 : CGFloat([m.tailscale.healthy, m.ssh.healthy, m.agent.healthy].filter { $0 }.count) / 3).stroke(m.ready ? Color.green : Color.accentColor, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90)); Image(systemName: m.ready ? "checkmark.shield.fill" : "desktopcomputer").font(.system(size: 58)).foregroundStyle(m.ready ? Color.green : Color.accentColor) }.frame(width: 160, height: 160).padding(.top, 18)
                            Text(m.t(m.controllerConnected ? "Connected to Muse" : "Waiting for controller")).font(.system(size: 22, weight: .bold))
                            if m.controllerConnected, let last = m.lastControllerActivity {
                                Text("\(m.t("Last activity")) · \(last.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else if !m.controllerAccessEnabled {
                                Text(m.t("Controller access is paused")).font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text(m.t("Waiting for the Muse controller to connect")).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(m.t("Tailscale → SSH → MuseLinkMac → agent-desktop")).font(.caption).foregroundStyle(.secondary)
                            HStack(spacing: 30) { VStack(spacing: 6) { Text(m.latency.map { String(format: "%.0f ms", $0) } ?? "—").font(.system(size: 26, weight: .semibold, design: .rounded)); Text(m.t("Muse controller latency")).font(.caption).foregroundStyle(.secondary) }; Rectangle().fill(.secondary.opacity(0.2)).frame(width: 1, height: 40); TimelineView(.periodic(from: .now, by: 1)) { c in VStack(spacing: 6) { Text(elapsed(m.overallSince, now: c.date)).font(.system(size: 23, weight: .semibold, design: .monospaced)); Text(m.t("All services ready for")).font(.caption).foregroundStyle(.secondary) } } }.padding(.vertical)
                            Button(m.t("Open setup guide")) { m.showWizard = true }.buttonStyle(.borderedProminent).controlSize(.large)
                        }.frame(maxWidth: .infinity).padding(.vertical, 18)
                    }
                    Card(title: m.t("Next step"), icon: "sparkles") { Text(m.t("Export the connection Markdown and give it to your controller agent. Remote verification must be run from that machine.")).font(.callout).foregroundStyle(.secondary); Button(m.t("Save as Markdown")) { m.exportMarkdown() } }
                    Card(title: m.t("Controller latency"), icon: "waveform.path") {
                        HStack(alignment: .firstTextBaseline) {
                            Text(m.latency.map { String(format: "%.1f ms", $0) } ?? "—")
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                            Spacer()
                            Text(m.controllerAddress.isEmpty ? m.t("No controller peer yet") : m.controllerAddress)
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        ControllerLatencyChart(samples: m.latencySamples, connected: m.controllerConnected)
                            .frame(height: 96)
                        Text(m.t("Tailscale ping round-trip time to the controller. The line breaks when the controller is inactive or unreachable."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity)
                VStack(spacing: 16) { HealthCard(name: "Tailscale", icon: "network", health: m.tailscale, network: true); HealthCard(name: "SSH", icon: "terminal", health: m.ssh); HealthCard(name: "agent-desktop", icon: "cursorarrow.click.2", health: m.agent) }.frame(width: 275)
            }.padding(.horizontal, 26).padding(.bottom, 26)
        }
    }
}
struct ControllerLatencyChart: View {
    var samples: [LatencySample]
    var connected: Bool
    var body: some View {
        Canvas { context, size in
            guard !samples.isEmpty else { return }
            for fraction in [0.25, 0.5, 0.75] {
                var grid = Path(); grid.move(to: CGPoint(x: 0, y: size.height * fraction)); grid.addLine(to: CGPoint(x: size.width, y: size.height * fraction))
                context.stroke(grid, with: .color(.secondary.opacity(0.13)), lineWidth: 1)
            }
            let values = samples.compactMap(\.milliseconds)
            let upper = max(40, (values.max() ?? 40) * 1.25)
            let denominator = max(1, samples.count - 1)
            var segment = Path()
            var hasPoint = false
            for (index, sample) in samples.enumerated() {
                guard let ms = sample.milliseconds else {
                    if hasPoint { context.stroke(segment, with: .color(connected ? .blue : .red), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)) }
                    segment = Path(); hasPoint = false
                    continue
                }
                let point = CGPoint(x: CGFloat(index) / CGFloat(denominator) * size.width,
                                    y: size.height - min(size.height, CGFloat(ms / upper) * size.height))
                if hasPoint { segment.addLine(to: point) } else { segment.move(to: point); hasPoint = true }
            }
            if hasPoint { context.stroke(segment, with: .color(connected ? .blue : .red), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)) }
        }
    }
}
struct NetworkView: View {
    @EnvironmentObject var m: AppModel
    @State var details = false
    var body: some View {
        ScrollView { VStack(spacing: 20) {
            Button { details.toggle() } label: {
                Card(title: "Tailscale", icon: "network") {
                    HStack { StatusPill(ok: m.tailscale.healthy, text: m.t(m.tailscale.healthy ? "Online" : "Offline")); Spacer(); Image(systemName: "chevron.right") }
                    InfoRow(label: m.t("Tailscale IP"), value: m.config.tailscaleIP)
                    InfoRow(label: "MagicDNS", value: m.config.magicDNS)
                    InfoRow(label: m.t("Route"), value: m.route == "No active peer" ? m.t("No active peer") : m.route)
                    InfoRow(label: m.t("CLI path"), value: m.detectedTailscalePath.isEmpty ? m.t("No usable CLI found") : m.detectedTailscalePath)
                    Text(m.t(m.tailscale.detail)).font(.caption).foregroundStyle(.secondary)
                    InfoRow(label: m.t("Last checked"), value: m.lastCheck?.formatted() ?? "—")
                }
            }.buttonStyle(.plain)
            if details { Card(title: m.t("Network details")) { Text(m.t("Direct or relay describes each active peer connection. No active peer means the route is not yet known. The confirmed IP and MagicDNS values are used in exports.")).font(.callout).foregroundStyle(.secondary); InfoRow(label: m.t("Detected IP"), value: m.detectedIP); InfoRow(label: m.t("Detected MagicDNS"), value: m.detectedDNS); Button(m.t("Review network details")) { m.networkSheet = true } } }
            HStack { Button(m.t("Open Tailscale")) { m.open("file:///Applications/Tailscale.app") }; Button(m.t("Reconnect")) { Task { await m.connect(true) } }; Spacer(); Button(m.t("Refresh")) { Task { await m.refresh() } } }
        }.padding(.horizontal, 26).padding(.bottom, 26) }
    }
}
struct ConnectionInfoView: View {
    @EnvironmentObject var m: AppModel
    var body: some View { ScrollView { VStack(spacing: 20) {
        Card(title: m.t("This Mac"), icon: "desktopcomputer") { InfoRow(label: m.t("Device name"), value: m.config.hostName); InfoRow(label: m.t("Tailscale IP"), value: m.config.tailscaleIP); InfoRow(label: "MagicDNS", value: m.config.magicDNS); InfoRow(label: m.t("SSH user"), value: m.config.sshUser); InfoRow(label: m.t("SSH port"), value: String(m.config.sshPort)) }
        Card(title: m.t("Connection command"), icon: "terminal") { Text(m.config.sshCommand).font(.system(.title3, design: .monospaced)).textSelection(.enabled).padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10)); HStack { Button(m.t("Copy command")) { m.copyCommand() }; Spacer(); Button(m.t("Save as Markdown")) { m.exportMarkdown() }.buttonStyle(.borderedProminent) }; Text(m.t("Contains your auth key. Save privately and send only to your controller.")).font(.caption).foregroundStyle(.secondary) }
        Card(title: m.t("Verify the connection"), icon: "checkmark.shield") { Text(m.t("The controller must join your tailnet and run SSH with its own private key. This Mac only checks local SSH responsiveness.")).foregroundStyle(.secondary); HStack { Button(m.t("Probe local SSH")) { Task { await m.verifySSH() } }; Button(m.t("Verify desktop loop")) { Task { await m.verifyDesktop() } } }.disabled(m.busy); Text(m.t("The desktop test reads a snapshot, clicks a dedicated test button, then verifies the counter in a new snapshot.")).font(.caption).foregroundStyle(.secondary) }
    }.padding(.horizontal, 26).padding(.bottom, 26) } }
}
private enum ActivityTab: String, CaseIterable { case all = "All", activities = "Activity", logs = "Logs" }

struct ActivitiesView: View {
    @EnvironmentObject var m: AppModel
    @State private var tab: ActivityTab = .all
    @State private var query = ""
    @State private var showClearConfirmation = false

    private var events: [ActivityEvent] {
        let all = m.records.map(ActivityEvent.record) + m.logs.map(ActivityEvent.log)
        return all.filter { event in
            switch tab {
            case .all: return true
            case .activities: return event.kind == .activity
            case .logs: return event.kind == .log
            }
        }.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.detail.localizedCaseInsensitiveContains(query) }
            .sorted { $0.time > $1.time }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                HStack(spacing: 2) {
                    ForEach(ActivityTab.allCases, id: \.self) { value in
                        Button { tab = value } label: {
                            Text(m.t(value.rawValue)).font(.system(size: 12, weight: tab == value ? .semibold : .regular))
                                .foregroundStyle(tab == value ? Color.primary : Color.secondary)
                                .padding(.horizontal, 15).padding(.vertical, 8)
                                .background(tab == value ? Color.primary.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
                TextField(m.t("Search activities"), text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                Spacer()
                Button(m.t("Clear")) { showClearConfirmation = true }
                    .disabled((tab == .logs ? m.logs.isEmpty : tab == .activities ? m.records.isEmpty : m.logs.isEmpty && m.records.isEmpty))
            }
            HStack {
                Text(m.t("Time")).frame(width: 170, alignment: .leading)
                Text(m.t("Operation")).frame(maxWidth: .infinity, alignment: .leading)
                Text(m.t("Result")).frame(width: 110, alignment: .trailing)
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(events) { event in
                        HStack(spacing: 14) {
                            Text(event.time.formatted(date: .numeric, time: .shortened))
                                .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                                .frame(width: 170, alignment: .leading)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 7) {
                                    Text(m.t(event.title)).font(.system(size: 13, weight: .medium))
                                    Text(m.t(event.kind == .activity ? "Activity" : "Logs"))
                                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                }
                                if !event.detail.isEmpty {
                                    Text(event.detail).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                                        .lineLimit(2).textSelection(.enabled)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            if let success = event.success {
                                StatusPill(ok: success, text: m.t(success ? "Passed" : "Failed")).frame(width: 110, alignment: .trailing)
                            } else {
                                Text(m.t("Log")).font(.caption).foregroundStyle(.secondary).frame(width: 110, alignment: .trailing)
                            }
                        }.padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Color.primary.opacity(events.first?.id == event.id ? 0.035 : 0.0))
                        Divider().padding(.leading, 14)
                    }
                    if events.isEmpty {
                        Text(m.t("No activity yet.")).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(28)
                    }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
            HStack {
                Text("\(events.count) \(m.t("items"))").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(m.t("Activity and logs are ordered together by time.")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 26).padding(.bottom, 26)
        .confirmationDialog(m.t("Clear activity and logs?"), isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button(m.t("Clear"), role: .destructive) {
                if tab != .logs { m.records.removeAll(); try? AppPaths.write(m.records, file: "connections.json") }
                if tab != .activities { m.logs.removeAll(); try? AppPaths.write(m.logs, file: "logs.json") }
            }
            Button(m.t("Cancel"), role: .cancel) { }
        } message: { Text(m.t("This only clears the local activity history.")) }
    }
}
