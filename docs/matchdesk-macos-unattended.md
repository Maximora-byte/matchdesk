# MatchDesk macOS 无人值守

Mac 已启动且停在系统登录窗口时，可用装有系统辅助服务并已授权的 RustDesk 连接。首次在应用内设独立的永久密码，并确认连接审批接受密码，上海 ID／中继服务器和公钥继续使用原有设置。Sunshine 在用户桌面会话建立后启动。 [RustDesk 无人值守说明](https://rustdesk.com/blog/rustdesk-unattended-access-setup/) · [RustDesk macOS 权限](https://rustdesk.com/docs/en/client/mac/)

## 配置与检查

1. 将官方 `RustDesk.app` 放到 `/Applications`，在已登录的桌面上按主窗口提示授权屏幕录制、辅助功能和所需的输入监控，再点 **Install** 安装登录窗口辅助服务。若使用已有安装，检查服务状态、屏幕和键鼠权限及上海服务器配置。
2. 将对应架构的官方 `Sunshine.app` 放到「应用程序」，首次打开时授权屏幕录制和所需的输入及音频权限。在本机管理页配置 Sunshine，然后用 Moonlight 完成首次 PIN 配对。项目采用的 Sunshine `v2026.914.233613` 将 macOS 主机标记为实验性，原生系统音频需要 macOS 14 或更高版本，这个版本的 Mac 主机缺少游戏手柄支持。 [Sunshine macOS 说明](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2getting__started.html#macos)
3. 在要用于串流的 Mac 用户桌面里运行下面的命令。它注册一个当前用户的 LaunchAgent，并让 Sunshine 在该用户之后每次登录时启动。普通的 Tailscale Mac App 继续使用已授权的设备身份。 [Apple 登录项说明](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) · [Tailscale macOS 版本说明](https://tailscale.com/docs/concepts/macos-variants)

```bash
bash packaging/unix-host/macos-unattended.sh --enable-sunshine-login
bash packaging/unix-host/macos-unattended.sh --check
```

`--check` 读取当前的 RustDesk 服务、FileVault 状态、Tailnet 地址、图形会话及 Sunshine 本机 GameStream 响应。退出码 `0` 表示这次检查的运行条件已满足。重启恢复、锁屏串流、屏幕录制权限和实际输入需要用另一台设备验收。停用 MatchDesk 注册的自动启动项时，在同一用户桌面运行 `bash packaging/unix-host/macos-unattended.sh --disable-sunshine-login`。

## 重启、注销与锁屏

| 场景 | 远控与串流 |
| --- | --- |
| 用户已登录 | RustDesk 可远控，Sunshine 登录后自动启动。锁屏后仍需实际验证画面、音频和输入。 |
| 启动卷已解锁，停在 macOS 登录窗口 | 授权过的 RustDesk 官方辅助服务可经上海服务器接入登录窗口。先远程登录再使用 Sunshine。 |
| FileVault 等待启动卷解锁 | RustDesk、Sunshine 和普通用户态网络服务均需等待解锁。Apple silicon 且运行 macOS 26 或更新版本时，若已启用 Remote Login 且网络可达，Apple 提供重启后通过 SSH 解锁的途径。 [Apple FileVault 部署说明](https://support.apple.com/guide/security/sec8447f5049/web) |

普通 Tailscale Mac App（包括官网独立版和 App Store 版）在用户登录会话中运行。确需 macOS 登录前接入 Tailnet 的主机，可以由管理员依官方说明单独部署开放源代码版 `tailscaled` 系统服务。MatchDesk 只检查现有部署，设备身份、节点认证和组网配置仍由 Tailscale 管理。 [Tailscale 无人值守说明](https://tailscale.com/docs/how-to/run-unattended) · [Tailscale macOS 版本对照](https://tailscale.com/docs/concepts/macos-variants)

验收时至少从另一台设备完成三次独立连接。先锁屏再连接，注销后停在 macOS 登录窗口连接，最后重启后在适用的解锁条件下再次连接。进入桌面后，从 Moonlight 验证配对、画面、声音和键鼠。若主机无显示器，也要按实际显示输出配置验收画面。
