# MatchDesk 无人值守主机

初次设置完成后，主机重启或注销时，现场无人也能恢复远程桌面。通过远控进入常规图形会话后，再对同一台主机启动游戏串流。首次设备授权、系统权限提示和 Sunshine 的 PIN 配对仍在各自组件里完成。

主机必须完成系统启动并联网。配置了启动前磁盘解锁密码的机器，需先完成解锁，系统服务才会启动。

## 平台设置

| 主机 | 重启后连接桌面 | 游戏串流 |
| --- | --- | --- |
| Windows x64 | 通过已安装的 RustDesk 服务连接，使用已配置的永久密码。新装 Tailscale 已启用无人值守。已有安装由平时使用该设备的 Windows 用户启用。 | Sunshine 服务会启动。用 RustDesk 登录或解锁到常规桌面，再连接 Moonlight。没有实体屏幕时，GPU 仍需能识别一个有效的显示输出。 |
| Ubuntu 24.04 x64 | 配置 RustDesk 系统服务和永久密码。当前打包用标准版 RustDesk，重启后访问登录界面走 GDM 的 Xorg 登录界面。Linux 的 Tailscale 系统服务可以在用户登录前运行。 | 在目标桌面用户的会话内启用 Sunshine 服务。重启后用 RustDesk 远程登录到桌面，再启动串流。无实体屏幕的主机可用 HDMI 虚拟显示器插头，或按 GPU 和桌面配置虚拟显示。 |
| macOS | 安装并授权 RustDesk 登录窗口助手。独立版和 App Store 版 Tailscale 随用户会话运行。需要登录前的 Tailnet 连通性时，可评估由管理员部署开源 `tailscaled` 的方案。FileVault 的启动卷解锁先于应用服务。 | 使用已登录的图形会话并完成 macOS 屏幕录制授权。首次设置和硬件抓屏仍需在实际主机验证。 |

- Windows 安装包沿用已有的上海 RustDesk 配置和 Tailscale 身份。 [Windows 主机设置](windows-host-setup.md) · [Tailscale 无人值守](https://tailscale.com/docs/how-to/run-unattended)
- Ubuntu 使用主机脚本启用后台服务。GDM 调整会备份原配置，设置在下次重启或重新启动显示管理器后生效。 [Ubuntu 主机设置](../packaging/unix-host/README.md) · [RustDesk Linux 文档](https://rustdesk.com/docs/en/client/linux/) · [Sunshine 无屏配置](https://app.lizardbyte.dev/2023-09-14-remote-ssh-headless-sunshine-setup/)
- macOS 可以用同一个主机脚本检查无人值守条件，也可以给当前图形用户启用 Sunshine 随登录启动。 [macOS 设置](matchdesk-macos-unattended.md) · [Tailscale macOS 版本差异](https://tailscale.com/docs/concepts/macos-variants) · [Apple FileVault 文档](https://support.apple.com/guide/security/sec8447f5049/web)
- iPhone、iPad 和 Android 可以操作无人值守桌面主机。作为被控端，iPhone 和 iPad 缺少系统级远控接口，Android 14 及以上的屏幕采集会话需要设备端确认。 [RustDesk 平台支持](https://rustdesk.com/docs/en/client/) · [Android 屏幕采集授权](https://developer.android.com/about/versions/14/behavior-changes-14#media-projection)

## 在目标主机验收

1. 同一台主机先完成一次远控和 Sunshine PIN 配对。从另一网络上的设备检查上海 RustDesk 连通性和 Tailnet 连通性。
2. 退出主机的桌面会话。在现场无人操作时远程进入登录界面，使用系统账号登录，再检查串流画面、音频和输入。
3. 在保留现场恢复方式的情况下重启主机。等网络恢复后，在任何用户现场登录之前重复上一步。
4. 如果主机日常无显示器，保持实际的无屏配置，再做一次重启验收。服务在运行或本机 `/serverinfo` 有响应，只能确认服务端口，实际收到画面、音频和输入才算串流通过。

WSL 适合验证安装和检查脚本。完整桌面的重启、登录界面、设备配对和抓屏验收使用原生系统或带图形桌面的虚拟机。
