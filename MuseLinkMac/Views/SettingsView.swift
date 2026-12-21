import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var m: AppModel
    @State var key = ""
    @State var publicKey = ""
    var body: some View { ScrollView { VStack(spacing: 20) {
        Card(title: m.t("General"), icon: "slider.horizontal.3") {
            Picker(m.t("Interface language"), selection: $m.config.language) { Text(m.t("Follow system")).tag("system"); Text("简体中文").tag("zh-Hans"); Text("English").tag("en") }.onChange(of: m.config.language) { _ in try? m.saveBasic(); m.applyLanguage() }
            Toggle(m.t("Launch MuseLinkMac at login"), isOn: Binding(get: { m.loginEnabled }, set: m.setLogin))
            Toggle(m.t("Show in Dock and enable Cmd+Q"), isOn: Binding(get: { m.showDockIcon }, set: m.setDockVisible))
            Text(m.t("On shows a Dock icon and enables Command+Q. Off keeps MuseLinkMac in menu-bar-only mode; close the window to hide it."))
                .font(.caption).foregroundStyle(.secondary)
            Toggle(m.t("Keep display awake while App is running"), isOn: Binding(get: { m.config.keepAwake }, set: m.setAwake))
            Text(m.t("Keeping awake does not unlock your Mac. Leave the user session unlocked for desktop control.")).font(.caption).foregroundStyle(.secondary)
            HStack { Button(m.t("Enable disconnect notifications")) { m.enableNotifications() }; Button(m.t("Check for updates")) { m.message = m.t("Release hosting is not configured yet. Update checks will be available after the repository is published.") }; Button(m.t("Open setup guide")) { m.showWizard = true } }
            Text(m.t("Release hosting is not configured yet. Update checks will be available after the repository is published.")).font(.caption).foregroundStyle(.secondary)
        }
        Card(title: "Tailscale", icon: "network") {
            HStack { StatusPill(ok: m.tailscale.healthy, text: m.t(m.tailscale.healthy ? "Online" : "Offline")); Spacer(); Button(m.t("Reconnect")) { Task { await m.connect(true) } }; Button(m.t("Log out")) { Task { await m.logout() } } }
            Field(title: m.t("Tailscale IP"), value: $m.config.tailscaleIP, hint: m.t("Find it in the Tailscale menu or run tailscale ip -4."))
            Field(title: "MagicDNS", value: $m.config.magicDNS, hint: m.t("Find the full device DNS name in the Tailscale admin console → Machines."))
            Button(m.t("Confirm network details")) { if m.saveNetwork() { m.message = m.t("Network details saved. No restart required.") } }
            Divider()
            AuthKeyEditor(key: $key)
        }
        Card(title: "SSH", icon: "terminal") {
            Field(title: m.t("Device name"), value: $m.config.hostName)
            Field(title: m.t("SSH user"), value: $m.config.sshUser, hint: m.t("Use the macOS account that is running MuseLinkMac."))
            HStack { Text(m.t("SSH port")); TextField("22", value: $m.config.sshPort, formatter: portFormatter).frame(width: 90).textFieldStyle(.roundedBorder); Spacer() }
            Text(m.t("Changing this port only changes connection metadata. Configure macOS sshd separately before using a custom port.")).font(.caption).foregroundStyle(.secondary)
            Field(title: m.t("Controller SSH public key"), value: $publicKey, hint: m.t("Ask your controller: “Send me your SSH public key.” Paste only its public key here. Its private key stays on the controller."))
            Button(m.t("Save SSH configuration")) { m.saveConfiguration(publicKey: publicKey); publicKey = "" }
            Text(m.t("Existing authorized_keys entries are preserved. A backup is saved before adding a key. Removing a key from this field does not revoke it; remove its line from authorized_keys to revoke access.")).font(.caption).foregroundStyle(.secondary)
            Divider()
            Text(m.t("Effective public configuration")).font(.caption).foregroundStyle(.secondary)
            Text("\(m.config.sshCommand)\nMagicDNS: \(m.config.magicDNS)\n\(m.t("Public key installed")): \(!m.config.publicKey.isEmpty ? m.t("Yes") : m.t("No"))\n\n\(m.records.last?.output ?? m.t("No connection output yet."))").font(.system(.caption, design: .monospaced)).textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        }
        Card(title: m.t("About the author")) { BrandLink(asset: "XLogo", label: "X @fdhynyy93448", url: "https://x.com/fdhynyy93448"); BrandLink(asset: "GitHubLogo", label: "GitHub @skylinexe7", url: "https://github.com/skylinexe7") }
    }.padding(.horizontal, 26).padding(.bottom, 26) } }
    var portFormatter: NumberFormatter { let f = NumberFormatter(); f.numberStyle = .none; f.minimum = 1; f.maximum = 65535; f.usesGroupingSeparator = false; return f }
}
struct BrandLink: View {
    var asset: String; var label: String; var url: String
    var body: some View { Link(destination: URL(string: url)!) { HStack(spacing: 10) { BrandLogo(asset: asset).frame(width: 20, height: 20); Text(label) }.foregroundStyle(.blue) }.buttonStyle(.plain) }
}
struct BrandLogo: View {
    var asset: String
    var body: some View {
        if let url = Bundle.main.url(forResource: asset, withExtension: "svg"), let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().renderingMode(.template).scaledToFit()
        } else {
            Image(systemName: asset == "XLogo" ? "xmark" : "chevron.left.forwardslash.chevron.right").resizable().scaledToFit().padding(2)
        }
    }
}
struct AuthKeyEditor: View {
    @EnvironmentObject var m: AppModel
    @Binding var key: String
    var body: some View { VStack(alignment: .leading, spacing: 10) {
        Text(m.t("Controller enrollment key")).font(.headline)
        Text(m.t("Tailscale admin console → Settings → Keys → Generate auth key. Choose Reusable and 90 days; revoke it in the console when no longer needed.")).font(.callout).foregroundStyle(.secondary)
        Link(m.t("Open Tailscale Keys"), destination: URL(string: "https://login.tailscale.com/admin/settings/keys")!)
        SecureField("tskey-auth-…", text: $key).textFieldStyle(.roundedBorder)
        HStack { Button(m.t("Save auth key to Keychain")) { m.saveAuthKey(key); if m.authKeySaved { key = "" } }; if m.authKeySaved { Label(m.t("Saved in Keychain"), systemImage: "lock.shield").font(.caption).foregroundStyle(.green) } }
        Text(m.t("Exports include this auth key so your controller can join. Never publish the exported file. Replace expired keys here, then export again.")).font(.caption).foregroundStyle(.secondary)
    } }
}
struct NetworkConfirmationView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    var body: some View { VStack(alignment: .leading, spacing: 20) {
        Text(m.t("Confirm this Mac's network details")).font(.title2).fontWeight(.bold)
        Text(m.t("We filled detected values when available. Check them in Tailscale, correct them if needed, then confirm. Your confirmed values are used in connection info and exports.")).foregroundStyle(.secondary)
        InfoRow(label: m.t("CLI path"), value: m.detectedTailscalePath.isEmpty ? m.t("No usable CLI found") : m.detectedTailscalePath)
        Text(m.t(m.tailscale.detail)).font(.caption).foregroundStyle(.secondary)
        Field(title: m.t("Tailscale IP"), value: $m.config.tailscaleIP, hint: m.t("Find it in the Tailscale menu or run tailscale ip -4."))
        Field(title: "MagicDNS", value: $m.config.magicDNS, hint: m.t("Find the full device DNS name in the Tailscale admin console → Machines."))
        InfoRow(label: m.t("Route"), value: m.route == "No active peer" ? m.t("No active peer") : m.route)
        HStack { Button(m.t("Cancel")) { dismiss() }; Spacer(); Button(m.t("Confirm network details")) { if m.saveNetwork() { dismiss() } }.buttonStyle(.borderedProminent) }
    }.padding(30).frame(width: 520) }
}
