import SwiftUI

struct WizardView: View {
    @EnvironmentObject var m: AppModel
    @State var step = 0
    @State var authKey = ""
    @State var publicKey = ""
    @State var networkPrompt = false
    @State private var cleanupAgentsPrompt = false
    @State private var selectedIllustration: WizardIllustration?
    let steps = ["Choose your language", "Enable Remote Login", "Configure the Muse controller", "Connect Tailscale", "Prepare your controller", "Add the controller's public key", "Install agent-desktop", "Grant desktop permissions", "Keep this Mac available", "You're almost ready"]
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("MuseLinkMac").font(.headline); Spacer(); Text("\(step + 1) / \(steps.count)").foregroundStyle(.secondary); Button { m.showWizard = false } label: { Image(systemName: "xmark") }.buttonStyle(.plain).help(m.t("Continue setup later")) }.padding(24)
            ProgressView(value: Double(step + 1), total: Double(steps.count)).tint(.accentColor)
            ScrollViewReader { proxy in
              ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(m.t(steps[step])).font(.system(size: 28, weight: .bold)).id("stepTitle")
                    content
                    if !WizardIllustration.forStep(step).isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Divider()
                            Text(m.t("Illustrated guide")).font(.headline)
                            Text(m.t("Click an image to enlarge it. Use Actual size to read small labels.")).font(.caption).foregroundStyle(.secondary)
                            ForEach(WizardIllustration.forStep(step)) { illustration in
                                WizardIllustrationCard(illustration: illustration) { selectedIllustration = illustration }
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(32)
              }
              .onChange(of: step) { _ in proxy.scrollTo("stepTitle", anchor: .top) }
            }
            Divider()
            HStack { if step > 0 { Button(m.t("Back")) { step -= 1 } }; Button(m.t("Recheck")) { Task { await m.refresh() } }.disabled(m.checking); if m.checking || m.busy { ProgressView().controlSize(.small) }; Spacer(); if step < steps.count - 1 { Button(m.t("Next")) { step += 1; if step == 3 && !m.config.confirmedNetwork { networkPrompt = true } }.buttonStyle(.borderedProminent) } else { Button(m.t("Finish setup")) { m.finishSetup() }.buttonStyle(.borderedProminent).disabled(!m.canFinish) } }.padding(24)
        }.frame(width: 660, height: 660)
        .sheet(isPresented: $networkPrompt) { NetworkConfirmationView().environmentObject(m) }
        .sheet(item: $selectedIllustration) { illustration in
            WizardIllustrationPreview(illustration: illustration).environmentObject(m)
        }
        .confirmationDialog(m.t("Remove duplicate agent-desktop copies?"), isPresented: $cleanupAgentsPrompt, titleVisibility: .visible) {
            Button(m.t("Remove duplicates"), role: .destructive) {
                let count = m.cleanupDuplicateAgents()
                m.message = m.t("Removed duplicate agent-desktop copies. Keep only the principal path authorized.") + " (\(count))"
            }
            Button(m.t("Cancel"), role: .cancel) {}
        } message: {
            Text(m.t("Only files named agent-desktop owned by your account will be removed. The principal copy is kept; other user files and permission settings are untouched."))
        }
        .alert(m.t("MuseLinkMac"), isPresented: Binding(get: { !m.message.isEmpty }, set: { if !$0 { m.message = "" } })) { Button(m.t("OK")) { m.message = "" } } message: { Text(m.message) }
    }
    @ViewBuilder var content: some View {
        switch step {
        case 0:
            Text(m.t("MuseLinkMac manages this Mac as the controlled device. Bring your own controller agent on another machine.")).foregroundStyle(.secondary)
            Picker(m.t("Interface language"), selection: $m.config.language) { Text(m.t("Follow system")).tag("system"); Text("简体中文").tag("zh-Hans"); Text("English").tag("en") }.pickerStyle(.radioGroup).onChange(of: m.config.language) { _ in try? m.saveBasic(); m.applyLanguage() }
            Text(m.t("Language changes immediately. You can change it again in Settings.")).font(.caption).foregroundStyle(.secondary)
        case 1:
            Text(m.t("Open System Settings → General → Sharing → Remote Login. Turn this on and allow your macOS account; this is the only switch required for an SSH connection."))
            Button(m.t("Open Sharing settings")) { m.open("x-apple.systempreferences:com.apple.Sharing-Settings.extension?RemoteLogin") }
            StatusPill(ok: m.ssh.healthy, text: m.t(m.ssh.detail))
            Text(m.t("Remote Login only opens SSH. MuseLinkMac now forwards desktop requests to its already-running App process, so this feature does not require Full Disk Access for sshd-keygen-wrapper." )).font(.callout).foregroundStyle(.secondary)
            Text(m.t("Leave sshd-keygen-wrapper out of Full Disk Access for this setup. Granting it would broaden access for SSH-launched programs and is unrelated to MuseLinkMac screenshots." )).font(.caption).foregroundStyle(.secondary)
            Text(m.t("If SSH fails, check Remote Login, the allowed users, firewall rules, and the configured port. Custom ports must already be configured in sshd.")).font(.caption).foregroundStyle(.secondary)
        case 2:
            Text(m.t("Send ForAgent.md to Muse to configure the Muse controller."))
            Button(m.t("Save ForAgent.md")) { m.exportControllerGuide() }
            Text(m.t("Save the file, then attach it in your conversation with Muse. After sending it, click Next to continue setting up this Mac.")).foregroundStyle(.secondary)
        case 3:
            Text(m.t("Install the official Tailscale client, then log in. No account yet? Create a free account."))
            HStack { Button(m.t("Download verified Tailscale installer")) { Task { await m.installTailscale() } }.disabled(m.busy); Link(m.t("Create a free Tailscale account"), destination: URL(string: "https://login.tailscale.com/start")!) }
            Button(m.t("Open Tailscale")) { m.open("file:///Applications/Tailscale.app") }
            Text(m.t("In the Tailscale menu, enable Launch at Login. This is separate from MuseLinkMac's login setting."))
            Toggle(m.t("I enabled Tailscale Launch at Login"), isOn: $m.config.confirmedTailscaleStartup).onChange(of: m.config.confirmedTailscaleStartup) { _ in try? m.saveBasic() }
            Button(m.t("Review network details")) { networkPrompt = true }
            StatusPill(ok: m.config.confirmedNetwork && m.tailscale.healthy, text: m.t(m.config.confirmedNetwork ? "Network details confirmed" : "Confirm the IP and MagicDNS"))
            Divider()
            Text(m.t("Automatic detection")).font(.headline)
            InfoRow(label: m.t("Client form"), value: m.detectedTailscalePath.contains("Tailscale.app") ? m.t("App Store / app bundle CLI") : (m.detectedTailscalePath.isEmpty ? m.t("Not detected") : m.t("PATH / standalone CLI")))
            InfoRow(label: m.t("CLI path"), value: m.detectedTailscalePath.isEmpty ? m.t("No usable CLI found") : m.detectedTailscalePath)
            InfoRow(label: m.t("Detected IPv4"), value: m.detectedIP)
            InfoRow(label: m.t("Detected MagicDNS"), value: m.detectedDNS)
            Text(m.t(m.tailscale.detail)).font(.caption).foregroundStyle(.secondary)
            Text(m.t("If detection fails, first open Tailscale and log in; for Standalone enable CLI integration; for App Store allow its network extension. The fields above remain editable as a manual fallback. Click Recheck after fixing it—do not restart the wizard." )).font(.caption).foregroundStyle(.secondary)
        case 4:
            AuthKeyEditor(key: $authKey)
        case 5:
            Text(m.t("Ask your controller: “Send me your SSH public key.” Paste only its public key here. Its private key stays on the controller."))
            Field(title: m.t("SSH user"), value: $m.config.sshUser)
            HStack { Text(m.t("SSH port")); TextField("22", value: $m.config.sshPort, format: .number).frame(width: 90).textFieldStyle(.roundedBorder) }
            Field(title: m.t("Controller SSH public key"), value: $publicKey)
            Button(m.t("Save SSH configuration")) { m.saveConfiguration(publicKey: publicKey); publicKey = "" }
            StatusPill(ok: !m.config.publicKey.isEmpty, text: m.t(m.config.publicKey.isEmpty ? "Public key required" : "Public key installed"))
            Text(m.t("Existing authorized_keys entries are preserved. A backup is saved before adding a key. Removing a key from this field does not revoke it; remove its line from authorized_keys to revoke access.")).font(.caption).foregroundStyle(.secondary)
        case 6:
            Text(m.t("Install agent-desktop v1.4.0 from its official GitHub Release. MuseLinkMac uses one principal binary at a fixed path inside the App bundle when available; its helper stays beside the CLI. The same path is used for permission checks and upgrades."))
            Button(m.t("Install verified agent-desktop")) { Task { await m.installAgent() } }.disabled(m.busy)
            StatusPill(ok: m.hasAgent, text: m.t(m.hasAgent ? "Installed" : "Not installed"))
            InfoRow(label: m.t("Principal copy"), value: m.agentPrincipalPath)
            Text(m.t("Copies found on this Mac")).font(.headline)
            if m.agentInstallations.isEmpty { Text(m.t("No copies found yet; click Recheck.")).font(.caption).foregroundStyle(.secondary) }
            ForEach(m.agentInstallations) { installation in
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Image(systemName: installation.path == m.agentPrincipalPath ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(installation.path == m.agentPrincipalPath ? .green : .orange); Text(installation.path == m.agentPrincipalPath ? m.t("Principal") : m.t("Duplicate")); Text(installation.version).font(.caption).foregroundStyle(.secondary) }
                    Text(installation.path).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }.padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
            if !m.duplicateAgents.isEmpty {
                Button(m.t("Review and clean duplicate copies")) { cleanupAgentsPrompt = true }.buttonStyle(.borderedProminent)
                Text(m.t("Duplicate copies can create separate TCC permission entries. Clean them up, then grant permissions only to the principal path below.")).font(.caption).foregroundStyle(.secondary)
            }
            Text(m.agentPrincipalPath).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
        case 7:
            Text(m.t("Open Privacy & Security and enable Accessibility and Screen Recording for MuseLinkMac only. MuseLinkMac is now the responsible process and launches agent-desktop itself; do not add agent-desktop or sshd-keygen-wrapper for this connection path. Automation status is also checked; macOS only presents that prompt when a feature actually needs to control another app."))
            Button(m.t("Open Accessibility settings")) { m.open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") }
            Button(m.t("Open Screen Recording settings")) { m.open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") }
            Button(m.t("Reveal principal agent-desktop")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: m.agentPrincipalPath)]) }
            HStack { StatusPill(ok: m.permissions.accessibility, text: m.t("Accessibility")); StatusPill(ok: m.permissions.screenRecording, text: m.t("Screen Recording")); StatusPill(ok: m.permissions.automation, text: m.t("Automation")) }
            Text(m.t("Only you can grant these macOS permissions. After granting, recheck; macOS may ask you to restart the affected App.")).font(.caption).foregroundStyle(.secondary)
        case 8:
            Text(m.t("Keep this Mac powered, its user session signed in and unlocked, and the display awake. Locking or logging out can stop desktop control."))
            Toggle(m.t("Keep display awake while App is running"), isOn: Binding(get: { m.config.keepAwake }, set: m.setAwake))
            StatusPill(ok: !m.screenLocked, text: m.t(m.screenLocked ? "Screen is locked" : "User session is unlocked"))
            Toggle(m.t("I will keep this Mac awake and unlocked"), isOn: $m.config.confirmedAwake).onChange(of: m.config.confirmedAwake) { _ in try? m.saveBasic() }
        default:
            HStack { StatusPill(ok: m.tailscale.healthy, text: "Tailscale"); StatusPill(ok: m.ssh.healthy, text: "SSH"); StatusPill(ok: m.agent.healthy, text: "agent-desktop") }
            Text(m.t("All three services must be ready. Then export the Markdown and give it to your controller agent (for example Muse); it contains the commands needed to join and verify the connection."))
            Button(m.t("Export connection .md")) { m.exportMarkdown() }.buttonStyle(.borderedProminent)
            Button(m.t("Verify desktop loop")) { Task { await m.verifyDesktop() } }.disabled(m.busy)
            Text(m.t("Before finishing: confirm IP/MagicDNS, Tailscale login startup, a saved auth key, an installed public key, and an awake/unlocked session. Remote controller verification is the final deployment step.")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Artwork is kept in a bundle folder so both build paths use the same images.
private struct WizardIllustration: Identifiable {
    var asset: String
    var title: String
    var caption: String
    var id: String { asset }
    var image: NSImage? {
        guard let url = Bundle.main.url(forResource: asset, withExtension: "png", subdirectory: "WizardImages") else { return nil }
        return NSImage(contentsOf: url)
    }

    static func forStep(_ step: Int) -> [WizardIllustration] {
        switch step {
        case 2:
            return [.init(asset: "controller-guide", title: "Send the controller guide to Muse", caption: "Save ForAgent.md and send it as an attachment in your Muse conversation. Keep the SSH public key Muse returns for step 6.")]
        case 4:
            return [
                .init(asset: "tailscale-keys-location", title: "1. Open the Tailscale key page", caption: "Open the Tailscale admin console → Settings → Keys, then choose Generate auth key."),
                .init(asset: "tailscale-auth-key-copy", title: "2. Generate, copy, and save the auth key", caption: "Choose Reusable and 90 days. Copy your new tskey-auth- key, paste it into the field above, then save it to Keychain.")
            ]
        case 5:
            return [.init(asset: "controller-guide", title: "Copy the SSH public key returned by Muse", caption: "Copy the full ssh-ed25519 or ssh-rsa public-key line from Muse. Paste it into Controller SSH public key above, then save the SSH configuration.")]
        case 7:
            // The old screenshots instructed users to add an unsigned helper
            // to TCC. P0 moves execution into MuseLinkMac, so that visual guide
            // is intentionally removed rather than shown as stale advice.
            return []
        case 9:
            return [.init(asset: "connection-approval", title: "Send the connection file to Muse", caption: "Export the connection Markdown and send it to Muse. In the illustrated Tailscale request, choose Always allow if you want Muse to join your network and connect.")]
        default:
            return []
        }
    }
}

private struct WizardIllustrationCard: View {
    @EnvironmentObject var m: AppModel
    var illustration: WizardIllustration
    var open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(m.t(illustration.title)).font(.subheadline).fontWeight(.semibold)
            Text(m.t(illustration.caption)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let image = illustration.image {
                Button(action: open) {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(alignment: .bottomTrailing) {
                            Label(m.t("Enlarge image"), systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.caption).padding(8).background(.regularMaterial, in: Capsule()).padding(10)
                        }
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help(m.t("Enlarge image"))
                .accessibilityLabel(m.t(illustration.title) + ". " + m.t("Enlarge image"))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct WizardIllustrationPreview: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var actualSize = false
    var illustration: WizardIllustration

    private var previewSize: CGSize {
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1024, height: 768)
        return CGSize(width: min(1040, screen.width - 80), height: min(760, screen.height - 100))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(m.t(illustration.title)).font(.headline)
                Spacer()
                Picker(m.t("Image size"), selection: $actualSize) {
                    Text(m.t("Fit to window")).tag(false)
                    Text(m.t("Actual size")).tag(true)
                }.pickerStyle(.segmented).frame(width: 220)
                Button(m.t("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(20)
            Text(m.t(illustration.caption)).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 20).padding(.bottom, 16)
            Divider()
            if let image = illustration.image {
                GeometryReader { geometry in
                    if actualSize {
                        ScrollView([.horizontal, .vertical]) {
                            let pixels = image.representations.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) }
                                .max(by: { $0.width < $1.width }) ?? image.size
                            Image(nsImage: image).resizable().frame(width: pixels.width, height: pixels.height).padding(16)
                        }
                    } else {
                        Image(nsImage: image).resizable().scaledToFit()
                            .frame(width: geometry.size.width, height: geometry.size.height).padding(16)
                    }
                }
                .padding(0)
            }
        }
        .frame(width: previewSize.width, height: previewSize.height)
    }
}
