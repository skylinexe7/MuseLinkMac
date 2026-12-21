import SwiftUI

struct Card<Content: View>: View {
    var title: String
    var icon: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !title.isEmpty {
                HStack(spacing: 8) { if let icon { Image(systemName: icon).foregroundStyle(Color.accentColor) }; Text(title).font(.headline) }
            }
            content
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.primary.opacity(0.045), lineWidth: 1))
    }
}
struct StatusPill: View {
    var ok: Bool
    var text: String
    var body: some View { Label(text, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(ok ? Color.green : Color.red).padding(.horizontal, 10).padding(.vertical, 5).background((ok ? Color.green : Color.red).opacity(0.1), in: Capsule()) }
}
struct InfoRow: View {
    var label: String; var value: String
    var body: some View { HStack(alignment: .top) { Text(label).foregroundStyle(.secondary).frame(width: 130, alignment: .leading); Text(value.isEmpty ? "—" : value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.font(.system(size: 13)) }
}
struct Field: View {
    var title: String; @Binding var value: String; var hint: String = ""
    var body: some View { VStack(alignment: .leading, spacing: 6) { Text(title).font(.system(size: 12, weight: .medium)); TextField(title, text: $value).textFieldStyle(.roundedBorder); if !hint.isEmpty { Text(hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } } }
}
func elapsed(_ since: Date?, now: Date) -> String {
    guard let since else { return "—" }
    let s = max(0, Int(now.timeIntervalSince(since)))
    return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}
struct HealthCard: View {
    @EnvironmentObject var m: AppModel
    var name: String; var icon: String; var health: ServiceHealth; var network = false
    var body: some View {
        Card(title: name, icon: icon) {
            HStack { StatusPill(ok: health.healthy, text: m.t(health.healthy ? "Ready" : "Needs attention")); Spacer(); if network { Toggle("Tailscale", isOn: Binding(get: { health.healthy }, set: { on in Task { await m.connect(on) } })).labelsHidden().toggleStyle(.switch).disabled(m.busy) } }
            Text(m.t(health.detail)).font(.caption).foregroundStyle(.secondary)
            if network { Text(m.config.tailscaleIP.isEmpty ? "—" : m.config.tailscaleIP).font(.system(.body, design: .monospaced)); Text(m.route == "No active peer" ? m.t("No active peer") : m.route).font(.caption).foregroundStyle(.secondary) }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 4) {
                    Text(health.healthy ? m.t("Connected for") + "  " + elapsed(health.connectedAt, now: context.date) : m.t("Not connected")).font(.system(.caption, design: .monospaced))
                    if !health.healthy, let date = health.disconnectedAt { Text(m.t("Last disconnected") + " " + date.formatted(date: .abbreviated, time: .standard)).font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
    }
}
