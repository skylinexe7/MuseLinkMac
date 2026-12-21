import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fputs("FAIL: \(message)\n", stderr); exit(1) }
}
@main
struct ModelTests {
    static func main() throws {
        expect(Validation.ip("100.64.0.1"), "valid Tailscale address")
        expect(!Validation.ip("192.168.1.1"), "reject private LAN address")
        expect(Validation.dns("mac.tailnet.ts.net"), "valid MagicDNS")
        expect(!Validation.dns("mac.example.com"), "reject non-Tailscale DNS")
        expect(Validation.authKey("tskey-auth-abcdefghijklmnopqrstuvwxyz"), "valid auth key shape")
        expect(!Validation.authKey("tskey-ssh-abc"), "reject wrong key type")
        let grantedPermissions = AgentPermissions.parse(Data("{\"data\":{\"permissions\":{\"accessibility\":{\"state\":\"granted\"},\"screen_recording\":{\"state\":\"granted\"},\"automation\":{\"state\":\"granted\"}}}}".utf8))
        expect(grantedPermissions.allGranted, "require all three agent-desktop permissions")
        let unknownAutomation = AgentPermissions.parse(Data("{\"data\":{\"permissions\":{\"accessibility\":{\"state\":\"granted\"},\"screen_recording\":{\"state\":\"granted\"},\"automation\":{\"state\":\"unknown\"}}}}".utf8))
        expect(!unknownAutomation.allGranted, "do not treat unknown Automation state as granted")
        let tailscaleJSON = "{\"BackendState\":\"Running\",\"Self\":{\"Online\":true,\"TailscaleIPs\":[\"100.64.0.9\",\"fd7a::9\"],\"DNSName\":\"mac.tailnet.ts.net.\"},\"Peer\":{}}"
        let tailscale = try! TailscaleStatus.parse(Data(tailscaleJSON.utf8))
        expect(tailscale.running && tailscale.ip == "100.64.0.9", "read IPv4 from Self.TailscaleIPs")
        expect(tailscale.dns == "mac.tailnet.ts.net", "strip trailing MagicDNS dot")
        let needsLogin = try! TailscaleStatus.parse(Data("{\"BackendState\":\"NeedsLogin\"}".utf8))
        expect(!needsLogin.running && needsLogin.backendState == "NeedsLogin", "distinguish Tailscale login state")
        let pub = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBxqWm9mZXN0LWtleS1kYXRhLXRlc3QtMDAwMDAwMDA= test"
        expect((try? Validation.publicKey(pub)) != nil, "valid OpenSSH public key")
        expect((try? Validation.publicKey("ssh-ed25519 not-base64 test")) == nil, "reject malformed public key")
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("muselink-export-\(UUID().uuidString)")
        var c = AppConfig(); c.hostName = "Test Mac"; c.tailscaleIP = "100.64.0.1"; c.magicDNS = "mac.tailnet.ts.net"; c.publicKey = pub
        let md = try! ConnectionExport.render(config: c, authKey: "tskey-auth-abcdefghijklmnopqrstuvwxyz", chinese: false, appPath: "/Applications/MuseLinkMac.app")
        expect(md.contains("100.64.0.1"), "export includes configured IP")
        expect(md.contains("tskey-auth-abcdefghijklmnopqrstuvwxyz"), "export includes auth key")
        expect(md.contains("--remote-agent"), "export invokes the MuseLinkMac local gateway")
        expect(md.contains("screenshot"), "export requests an actual screenshot through the gateway")
        expect(md.contains("--verify-desktop"), "verification also uses the gateway")
        expect(!md.contains("Contents/Helpers/agent-desktop"), "export never launches the helper directly over SSH")
        expect(!md.contains("PRIVATE KEY"), "export excludes private key material")
        try md.write(to: temp, atomically: true, encoding: .utf8)
        expect(FileManager.default.fileExists(atPath: temp.path), "export is writable")
        try? FileManager.default.removeItem(at: temp)
        print("ModelTests passed")
    }
}
