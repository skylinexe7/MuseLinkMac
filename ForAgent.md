# ForAgent.md — 给控制端 Muse 的连接指南

你是控制端（controller）。目标电脑（Mac）上跑着 MuseLinkMac（菜单栏 App），它是被控端。你的任务：加入同一个 Tailscale 网络，SSH 连上那台 Mac，验证 agent-desktop 能操作它的界面，然后按用户指令办事。

## 0. 你会拿到的东西：连接 .md

用户会把 MuseLinkMac 导出的连接 .md 发给你，里面有：

- 设备名、Tailscale IP（100.x.x.x）、MagicDNS 名
- SSH 用户名、端口（默认 22）
- 连接命令
- 一个 Tailscale auth key（`tskey-auth-` 开头）
- 导出时间

先读 .md，拿到上面这几个值再动手。没有 .md 就先问用户要，不要猜 IP、用户名和端口。

## 1. 控制端要装的东西

- **Tailscale**（命令行版）：用来进网。装好后确认 `tailscale version` 能跑。
- **OpenSSH 客户端**（`ssh`）：一般系统自带，确认 `ssh -V` 能跑。
- **netcat**（`nc`，要支持 `-X connect -x` 代理参数）或 socat：只在网络受限的环境里才需要（见第 4 节）。
- **SSH 密钥对**（见第 2 节）。
- agent-desktop 不用装在控制端，它装在被控 Mac 上；具体调用方式看 .md 里写的命令。

## 2. SSH 密钥对

被控 Mac 只认写进 `~/.ssh/authorized_keys` 的公钥。私钥永远只留在控制端，绝不发给任何人、绝不写进 .md、绝不贴到聊天里。

先生成一对（没有就现生成）：

```
ssh-keygen -t ed25519 -f ~/.ssh/<你的密钥文件名> -N "" -C "<你的名字>-muselinkmac-controller"
```

然后把生成的 `.pub` 文件内容发给用户，让他粘进 App 的"控制端 SSH 公钥"那栏。

## 3. 进网（Tailscale）

标准做法（.md 里有 auth key 时）：

```
tailscale up --authkey=<.md 里的 auth key>
```

然后确认：

```
tailscale status
tailscale ip -4
```

看到已连接、拿到自己的 100.x 地址就行。

如果你的 Tailscale 不支持 `--authkey`（比如某些封装版），就跑 `tailscale up`，按提示走批准流程，把批准链接发给用户，让用户点开批准。批完再跑 `tailscale status` 确认。

## 4. 连 Mac（SSH）

标准做法（用户名和 IP 都从 .md 里拿）：

```
ssh -i ~/.ssh/<你的密钥文件名> <用户名>@<Tailscale IP>
```

第一次连会问 host key，确认是这台 Mac 就 yes。

如果你的环境直连不到 tailnet（比如受限 VM、普通网络到不了 100.x），就用你环境的 TCP 代理/隧道走 SSH（`ProxyCommand`），代理地址和端口以你的环境为准。代理凭证绝不要写进文件、写进 .md、贴到聊天里。

第一次向某个地址发请求可能需要用户批准，批一次之后，同一地址的其它端口和 TCP 服务都不用再批。所以全程只用一种地址形式（优先用 Tailscale IP），不要 IP 和 MagicDNS 混着用。

## 5. 验证

连上后先跑：

```
echo ok
```

看到 ok 说明 SSH 通了。

然后只使用连接 .md 给出的 `MuseLinkMac --remote-agent` 命令。SSH 子进程只是本地 socket 转发客户端；常驻 MuseLinkMac 才会启动 agent-desktop。不要在 SSH 会话内执行裸的 agent-desktop 路径。

1. `status`：读取 accessibility、screen_recording、automation 三项状态并如实汇报；
2. `screenshot --app <目标应用>`：接收 PNG base64，解码并检查 PNG 签名；snapshot 是可访问性结构，不等同于图片；
3. 按用户指令做安全操作后再 `snapshot`，对比确认结果。操作目标不明确或有副作用时先问用户。

工具输出或截图返回失败时保留原始错误。若 MuseLinkMac 没运行或用户已暂停控制端通道，应报告网关未连接；不得退回成 SSH 直接启动 agent-desktop。

## 6. 开始干活

验证通过后，回复用户"已连接"，并报三项状态：Tailscale / SSH / agent-desktop。

之后就按用户指令办事，循环是：快照 → 判断 → 操作 → 再快照确认。

掉线了就重连，IP 没变就不用新的 .md。

## 7. 不要做的事

- 不要把 SSH 私钥发给任何人、写进任何 .md、贴到聊天里。
- 不要用 ping / traceroute 判断 Mac 通不通（隧道只走 TCP，ICMP 不通不代表 Mac 挂了）。
- 不要跑 `tailscale down`（会把本机身份删掉，回来要重新批准）。
- 不要在 .md 之外猜 IP、用户名、端口；.md 没有就问用户。
- 不要批量自动操作；agent-desktop 每步都要有快照确认。

## 8. 出问题先查什么

- SSH 连不上：先确认 Tailscale 已连接（`tailscale status`），再确认 IP、用户名、端口和 .md 一致，最后确认 Mac 上远程登录开着、公钥写进 `authorized_keys` 了。
- auth key 过期（一般 90 天）：让用户在 Tailscale 后台重新生成一个，粘进 App，重新导出 .md。
- agent-desktop 没反应：确认 MuseLinkMac 常驻运行；辅助功能与屏幕录制已授予 MuseLinkMac；再次运行 status 并如实报告三项状态。本通道不需要把权限授予 SSH-launched agent-desktop 或 sshd-keygen-wrapper。
- 截图没返回 PNG：确认调用 `screenshot`（不是 snapshot）、输出包含 PNG base64，并检查真实远端状态。
- 操作没生效：先看 accessibility snapshot，再读取结果并验证；不要重复发送不确定的点击。
