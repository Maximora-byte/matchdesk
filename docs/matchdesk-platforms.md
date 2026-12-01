# MatchDesk 平台支持

MatchDesk 的设备入口提供远控和游戏串流。远控沿用 RustDesk 协议。已有客户端继续使用保存的上海 ID／中继服务器和公钥，新装的客户端在网络设置中导入自己的配置。串流沿用 Sunshine 与 Moonlight 的配对，跨网使用可信的 Tailnet。

## 客户端

| 系统 | 桌面远控 | 游戏串流 |
| --- | --- | --- |
| iPadOS、iOS | MatchDesk 内连接 | 内置 Moonlight 与可选 Tailnet。同一设备卡片可以切换两种连接，iPhone 与 iPad 分别加载适配自己的串流界面。 |
| Android | MatchDesk 内连接 | 内置预览可从设备卡片在 App 内配对和播放。兼容构建仍可调用外部 Moonlight。跨网时使用系统 Tailscale。 |
| Windows | MatchDesk 内连接 | 统一预览随包提供 Moonlight Qt。在设备卡片配对并打开独立串流窗口，沿用当前用户的 Moonlight 设置。跨网时使用系统 Tailscale。 |
| macOS、Linux | MatchDesk 内连接 | 从 MatchDesk 调用已安装的 Moonlight Qt 配对或启动 Sunshine 的 `Desktop` 应用。跨网时使用系统 Tailscale。 |
| Web | 需单独的 RustDesk Web 运行代码 | 浏览器串流未实现。 |

Windows、macOS、Linux 和 Android 的开发者预览由 **MatchDesk native client previews** 工作流生成。Windows 客户端预览是解压运行的程序目录。预览 Android APK 使用独立测试包名和 CI 调试签名，保留已安装的 RustDesk。更新测试 APK 可能需要相同签名，正式分发需自己的长期签名。iPhone 与 iPad 共用一个 IPA，沿用原型的应用标识，需签名后安装。

## 主机

- [无人值守设置与验收](matchdesk-unattended.md)覆盖登录界面、重启和无显示器使用。
- [Windows 防窥与扩展屏](matchdesk-windows-privacy.md)包含 RustDesk 本机屏保和 Sunshine 的显示配置。 [异地开机](../packaging/wake-relay/README.md)使用同一局域网的常在线节点。
- [高级功能拟定方案](superpowers/plans/2026-11-30-matchdesk-advanced.md)包含会员能力对照、严格防窥、画质、多屏和中转计划。 [严格防窥源码预览](../packaging/sunshine-strict/README.md) · [macOS 与 Linux 防窥方案](matchdesk-unix-privacy.md) · [设备级串流编辑](matchdesk-native-streaming.md)
- [Windows x64 一体安装包](windows-host-setup.md)包含统一入口，复用现有服务并安装缺少的组件。Sunshine 和 Tailscale 由 Windows 服务管理。
- [macOS 和 Linux 主机设置](../packaging/unix-host/README.md)提供同一检查工具。Ubuntu 24.04 x64 可以一次安装缺少的官方组件，其他系统使用各自官方包。实际抓屏、编码、输入和自动启动依赖系统及图形会话。
- iPhone、iPad 和 Android 作为远控与串流主控。Windows、macOS 和 Linux 承担无人值守主机和 Sunshine 串流服务。

第一次串流仍需在 Sunshine 输入配对 PIN。Tailscale 授权与 Sunshine 配对由各组件保存。测试包应先在目标设备验证远控、画面、音频和输入，再用于日常连接。
