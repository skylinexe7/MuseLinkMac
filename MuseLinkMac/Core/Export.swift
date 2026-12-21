import Foundation

enum ConnectionExport {
    static func render(config c: AppConfig, authKey: String, chinese: Bool, now: Date = Date(), appPath: String = "/Applications/MuseLinkMac.app") throws -> String {
        try Validation.config(c)
        guard Validation.authKey(authKey) else { throw InputError.invalid("Save a valid Tailscale auth key before exporting.") }
        guard !c.publicKey.isEmpty else { throw InputError.invalid("Save the controller's SSH public key before exporting.") }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
        let appExecutable = appPath + "/Contents/MacOS/MuseLinkMac"
        func remoteAgent(_ arguments: [String]) -> String {
            let invocation = ([shellQuote(appExecutable), "--remote-agent"] + arguments.map(shellQuote)).joined(separator: " ")
            return "\(c.sshCommand) \(shellQuote(invocation))"
        }
        let verificationInvocation = "\(shellQuote(appExecutable)) --verify-desktop"
        let verifyRemote = "\(c.sshCommand) \(shellQuote(verificationInvocation))"
        let remoteStatus = remoteAgent(["status"])
        let remoteScreenshot = remoteAgent(["screenshot", "--app", "MuseLinkMac"])
        let remoteSnapshot = remoteAgent(["snapshot", "--app", "MuseLinkMac", "-i"])

        if chinese {
            return """
            # 给 Muse 的连接提示词

            你是控制端。先把当前 Mac 的 MuseLinkMac.app 保持打开（它的本地控制网关必须运行），按以下信息连接；成功后汇报 Tailscale、SSH、agent-desktop 状态。

            ## 安全与前提

            - 控制端安装并登录 Tailscale；连接密钥仅用于加入 tailnet，使用后可在后台撤销。
            - 此文件包含 Tailscale auth key，不要公开分享。
            - SSH 只用于传输命令。agent-desktop 不会在 sshd/SSH 子进程中直接启动：SSH 调起 MuseLinkMac 的轻量转发入口，再通过本机私有 Unix socket 把命令交给已运行的 MuseLinkMac，由它启动 agent-desktop。
            - 如果 MuseLinkMac 没运行、用户暂停了控制连接，转发会明确失败；不要退回到直接运行 agent-desktop 的旧路径。

            ## 连接密钥与设备信息

            - Tailscale auth key：\(authKey)
            - 加入网络：`tailscale up --authkey=\(authKey)`
            - 设备：\(c.hostName)
            - Tailscale IP：\(c.tailscaleIP)
            - MagicDNS：\(c.magicDNS)
            - SSH 用户/端口：\(c.sshUser) / \(c.sshPort)
            - 导出时间：\(f.string(from: now))

            ## 连接与验证

            首次连接核对 SSH 主机指纹并保留 host key checking。先确认 SSH 可达：

            ```bash
            \(c.sshCommand) 'echo ok'
            ```

            接下来所有桌面操作必须经过 MuseLinkMac 的本机转发入口（不要执行 `agent-desktop` 路径）：

            ```bash
            \(remoteStatus)
            \(remoteScreenshot)
            \(remoteSnapshot)
            \(verifyRemote)
            ```

            `screenshot` 返回 agent-desktop JSON envelope，其中截图为 PNG 的 base64；解码后验证 PNG 签名（`89 50 4E 47 0D 0A 1A 0A`）。随后执行专用验证窗口的快照→点击→快照流程，确认计数加一。只操作标题为 MuseLinkMac Verification 的专用窗口；不要重复发送结果不确定的点击。状态必须来自远端命令原始输出，不能把本机状态代替远程验收。

            ## 结果报告

            报告 Tailscale / SSH / agent-desktop 三项状态和实测 screenshot/verification 结果。截图含屏幕私人内容，勿写入公共日志或上传到无关位置。失败时保留实际错误，不要声称已连接。
            """ + "\n"
        }
        return """
        # Connection prompt for Muse

        You are the controller. Keep MuseLinkMac.app open on the target Mac (its local control gateway must be running), connect with the details below, and report Tailscale, SSH, and agent-desktop status.

        ## Security and prerequisites

        - Install and sign in to Tailscale on the controller. Revoke the enrollment key from the admin console after use if appropriate.
        - This file contains a Tailscale auth key. Keep it private.
        - SSH is transport only. Do not launch agent-desktop as an sshd/SSH child: SSH invokes MuseLinkMac's small forwarding entry point, which sends the request over a private local Unix socket to the already-running MuseLinkMac app. The app then starts agent-desktop.
        - If MuseLinkMac is not running or controller access is paused, forwarding must fail clearly. Never fall back to the old direct agent-desktop path.

        ## Enrollment key and target

        - Tailscale auth key: \(authKey)
        - Join the tailnet: `tailscale up --authkey=\(authKey)`
        - Device: \(c.hostName)
        - Tailscale IP: \(c.tailscaleIP)
        - MagicDNS: \(c.magicDNS)
        - SSH user/port: \(c.sshUser) / \(c.sshPort)
        - Exported: \(f.string(from: now))

        ## Connect and verify

        Verify the SSH host fingerprint on first connection and keep host key checking enabled. Check SSH reachability first:

        ```bash
        \(c.sshCommand) 'echo ok'
        ```

        All desktop commands must use the MuseLinkMac local forwarding entry point (never execute the agent-desktop path directly):

        ```bash
        \(remoteStatus)
        \(remoteScreenshot)
        \(remoteSnapshot)
        \(verifyRemote)
        ```

        `screenshot` returns the agent-desktop JSON envelope with the PNG encoded as base64; decode it and verify the PNG signature (`89 50 4E 47 0D 0A 1A 0A`). Then run the dedicated verification-window snapshot → click → snapshot loop and verify the counter increments. Only interact with the window titled “MuseLinkMac Verification”; never repeat an uncertain click. Report the remote command output, not local state, as verification.

        ## Report

        Report Tailscale / SSH / agent-desktop and observed screenshot/verification results. Screenshots may contain private screen content; do not place them in public logs or upload them elsewhere. Preserve actual errors and never claim a connection without evidence.
        """ + "\n"
    }
}
