<p align="center">
  <img src="app-icon-clean.webp" width="112" alt="MuseLinkMac Logo">
</p>

<h1 align="center">MuseLinkMac</h1>

<p align="center">原生 macOS 远程桌面连接管理器</p>

<p align="center">
  <a href="https://github.com/skylinexe7/MuseLinkMac/releases"><img src="https://img.shields.io/github/v/release/skylinexe7/MuseLinkMac?style=flat-square&labelColor=333&color=2ea44f" alt="Release"></a>
  <a href="https://github.com/skylinexe7/MuseLinkMac/stargazers"><img src="https://img.shields.io/github/stars/skylinexe7/MuseLinkMac?style=flat-square&labelColor=333" alt="Stars"></a>
  <a href="https://github.com/skylinexe7/MuseLinkMac/releases"><img src="https://img.shields.io/github/downloads/skylinexe7/MuseLinkMac/total?style=flat-square&labelColor=333&color=0969da" alt="Downloads"></a>
  <a href="LICENSE-MIT"><img src="https://img.shields.io/badge/license-MIT%20OR%20Apache--2.0-6e7781?style=flat-square&labelColor=333&color=6e7781" alt="License: MIT OR Apache-2.0"></a>
  <a href="#quick-start"><img src="https://img.shields.io/badge/platform-macOS%2013%2B-555?style=flat-square&labelColor=333&color=555" alt="Platform: macOS 13+"></a>
</p>

<p align="center">
  <img src="MuseLinkMac-banner.png" width="800" alt="MuseLinkMac product banner">
</p>

MuseLinkMac 运行在被控 Mac 上，将 **Tailscale、SSH 与 agent-desktop** 连接成一个清晰、可控的远程桌面通道。它不是 AI 控制器本身，而是让 Muse 或其他控制端 Agent 能够安全接入这台 Mac 的原生菜单栏管理器。

<a id="features"></a>
## ✨ 特性

- **10 步设置向导**：从远程登录、Tailscale、公钥到桌面权限，按步骤完成配置，并在关键步骤提供图文说明。
- **三项健康检查**：集中查看 Tailscale、SSH、agent-desktop 的运行状态，以及 Accessibility、Screen Recording、Automation 权限。
- **App 责任进程网关**：SSH 只负责传输请求；常驻 MuseLinkMac 通过用户私有 Unix socket 接收请求并管理 agent-desktop。
- **控制端活动页**：按时间查看连接、操作与结果，支持「全部 / 活动 / 日志」筛选、搜索和清理。
- **延迟曲线**：定时采样控制端的 Tailscale 往返延迟，保留最近 90 个样本，断开时曲线清晰中断并标红。
- **菜单栏快捷控制**：常驻菜单栏、放大 Logo、异常红色提醒标记，以及一键暂停 / 恢复 Muse 控制端访问。
- **macOS 原生体验**：支持中英文界面、登录时启动、纯菜单栏模式，或显示 Dock 图标并启用 ⌘Q。

<a id="quick-start"></a>
## 🚀 快速开始

### 1. 准备环境

- macOS 13 或更高版本；本版本提供 Apple Silicon 与 Intel 通用 App。
- 在被控 Mac 安装并登录 [Tailscale](https://tailscale.com/)。
- 在「系统设置 → 通用 → 共享」开启「远程登录」。
- 准备控制端 Agent 的 SSH 公钥；私钥只保留在控制端。

### 2. 安装 MuseLinkMac

1. 从 [Releases](https://github.com/skylinexe7/MuseLinkMac/releases) 下载 `MuseLinkMac-1.2.0-macOS-universal.zip`，解压后将 `MuseLinkMac.app` 拖入 `/Applications`。
2. 首次打开若被 macOS 拦截，在 Finder 中右键 App，选择「打开」。本构建未使用 Developer ID 签名或 ad-hoc signing。
3. 打开 App，跟随设置向导完成 Tailscale、SSH、公钥和桌面权限配置。
4. 向导会按需下载并校验官方 `agent-desktop v1.4.0`；它不随本 App 预置。

### 3. 交给控制端 Agent

在 App 中点击「导出连接 .md」，把生成文件通过可信渠道交给 Muse 等控制端 Agent。该文件包含 Tailscale auth key，只能发送给你信任的控制端，不要提交到公开仓库或 Issue。

控制端应使用导出文件中的 `MuseLinkMac --remote-agent status`、`screenshot` 和验证命令；不要从 SSH 会话直接启动裸 `agent-desktop`。

## 📖 使用方法

### 仪表盘

仪表盘显示三项依赖的健康状态、控制端最近活动时间、当前延迟与滚动曲线。右上角的圆角按钮用于暂停或恢复 Muse 控制端入口；它不会替你关闭 Tailscale 网络。

### 活动页

活动页将控制端操作和本机日志按时间合并显示。可以按「全部」「活动」「日志」分类，搜索操作名称，或清理不再需要的历史记录。远程屏幕截图与快照不会被写入活动列表，但控制端返回内容仍可能包含隐私信息。

### 菜单栏

MuseLinkMac 保持在菜单栏运行。图标始终显示；依赖服务或必要配置异常时，图标右下角显示红色感叹号。菜单中可打开主窗口、重新检查服务、重连 Tailscale、复制连接命令，以及暂停 / 恢复控制端访问。

<a id="architecture"></a>
## 🧱 连接架构

```mermaid
flowchart LR
    A[控制端 Agent] <-->|加密网络| B[Tailscale]
    B <--> C[SSH]
    C --> D[MuseLinkMac 本地网关]
    D --> E[agent-desktop]
    E --> F[macOS 桌面与辅助功能]
```

SSH 子进程只运行轻量转发入口。MuseLinkMac 常驻进程校验本地 socket 对端身份，再由 App 负责启动和管理 `agent-desktop`。当 App 未运行或用户暂停了连接，网关会明确失败，不会回退到旧的 SSH 直接启动路径。

<a id="security-privacy"></a>
## 🔐 安全与隐私

- Tailscale auth key 保存于 macOS 钥匙串；SSH 私钥始终留在控制端。
- 本地网关使用每用户 Unix socket、0600 权限，并校验 peer UID。
- 权限状态如实区分 `granted`、`denied` 与 `unknown`；未知不等于已授权。
- MuseLinkMac 不会绕过锁屏、自动授予 TCC 权限或修改系统 TCC 数据库。
- 截图、快照和连接 Markdown 可能包含敏感信息；分享前请检查内容，泄露的 auth key 应立即在 Tailscale 后台撤销。

> **运行条件**：被控 Mac 需要保持开机、用户已登录且会话解锁。显示器防睡眠不会自动解锁 Mac，也不能替代系统权限授权。

## 📦 发布内容

本目录只提供 **macOS 版本**：

- `MuseLinkMac.app` — Universal App（arm64 + x86_64）
- `安装说明.txt` — 安装与首次授权提示
- `SHA256SUMS.txt` — 成品校验值
- `MuseLinkMac-banner.png` — GitHub 项目展示图

## 📄 License

本项目采用双协议：[MIT](LICENSE-MIT) OR [Apache-2.0](LICENSE-APACHE)，任选其一。

<p align="center"><sub>MuseLinkMac · 让连接清晰可见，让桌面控制尽在掌握。</sub></p>
