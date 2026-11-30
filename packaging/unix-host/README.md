# MatchDesk macOS / Linux 主机

MatchDesk 用 RustDesk 连接桌面，用 Moonlight 连接 Sunshine 串流。已有 RustDesk 实例继续使用它保存的上海 ID/中继服务器和公钥。以下流程复用官方组件和设备授权，适用于已经能在本机进入图形桌面的主机。

## macOS

1. 按芯片型号安装官方 RustDesk。首次运行时按系统提示授权屏幕录制、辅助功能和输入监控。已有安装可以直接使用。 [RustDesk macOS 安装说明](https://rustdesk.com/docs/en/client/mac/)
2. 安装 Tailscale 的独立版并在菜单栏登录，与 MatchDesk 串流端加入同一 Tailnet。按 macOS 提示批准网络扩展。 [Tailscale macOS 安装说明](https://tailscale.com/docs/install/mac)
3. 安装与芯片匹配的 Sunshine DMG，将 Sunshine 拖到「应用程序」。启动时批准屏幕录制和音频访问。需要在每次登录 macOS 时启动，可将 Sunshine 加入「系统设置 → 通用 → 登录项」。 [Sunshine macOS 安装说明](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2getting__started.html#macos)

Mac 上的 Sunshine 仍属实验性主机，暂不支持游戏手柄。macOS 14 或以上支持原生系统音频采集。Tailscale 标准 macOS 客户端以及上述 Sunshine 登录项都依赖用户登录会话。 [Sunshine 初始设置](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2getting__started.html#initial-setup) · [Tailscale 无人值守说明](https://tailscale.com/docs/how-to/run-unattended)

## Linux

Ubuntu 24.04 x64 可用一个联网安装入口。它会识别已有组件，从官方发布源下载缺少的包，逐一校验 SHA-256 后，再通过 APT 一次安装。安装使用当前系统的软件源解析依赖，需要 sudo 权限，也保留本机已有的 RustDesk 配置、Tailscale 身份和 Sunshine 配对状态。

```bash
bash packaging/unix-host/matchdesk-host.sh --install
```

此入口使用 RustDesk 1.5.3、Tailscale 1.104.7 和对应 Ubuntu 24.04 的 Sunshine 2026.914.233613 包。它不会添加软件源。如果 APT 提示索引过期，请刷新系统软件包索引后重试。其他 Linux 发行版或架构按下列官方流程安装。

1. 优先用发行版对应的官方 RustDesk 软件包。设备已配置时从原有客户端连接，首次配置可在「设置 → 网络」导入自己的服务器配置。Linux 登录前的远控能力受 Wayland/X11 和显示管理器影响。 [RustDesk Linux 安装说明](https://rustdesk.com/docs/en/client/linux/)
2. 通过适用于该发行版的官方方式安装 Tailscale，首次用 `sudo tailscale up` 完成浏览器授权。已有节点复用当前身份。Linux 上的 `tailscaled` 是系统守护进程。 [Tailscale Linux 安装说明](https://tailscale.com/docs/install/linux)
3. 安装发行版对应的 Sunshine 软件包。如果只能使用 Flatpak，按官方说明完成所需的附加配置。通过任一种方式安装后，对使用 systemd 的主机，在目标图形桌面的用户会话中运行下方命令，启用官方 Sunshine 用户服务。 [Sunshine Linux 安装说明](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2getting__started.html#install)

```bash
bash packaging/unix-host/matchdesk-host.sh --enable-sunshine
```

Sunshine 需要可用的屏幕捕获、音频和编码路径。Wayland 主机可能需要批准桌面门户分享，Flatpak 无法使用 KMS 捕获。上面的服务设置用于正常的用户图形会话。 [Sunshine Linux 初始设置](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2getting__started.html#initial-setup)

## 检查与配对

```bash
bash packaging/unix-host/matchdesk-host.sh --check
```

脚本检测已安装的 RustDesk、正在运行的 Tailscale 和 Sunshine 默认本机 GameStream 端口。状态检查只读取本机状态，退出码 `0` 表示三项检查通过。有自定义 Sunshine 端口时，请按原设置测试对应端口。需要手动启动 Sunshine 时，可运行脚本的 `--start-sunshine`，在 macOS 打开官方应用，或在 Linux 启动已安装的用户服务。

在主机本机浏览器打开 `https://localhost:47990`，首次使用时创建 Sunshine 管理账号。把检查命令给出的 Tailnet IPv4 填到 MatchDesk 的主机串流地址，启动串流后在 Sunshine 的 PIN 页完成设备配对。配对状态由 Sunshine 保存，Tailscale 设备身份由客户端保存。安全设置可在 Sunshine 管理页禁用 UPnP，并将管理页来源限制到 `pc`。主机有入站防火墙时，只按需允许可信的 Tailnet 设备访问串流端口。 [Sunshine 配对说明](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2getting__started.html#configuration) · [Sunshine 网络设置](https://github.com/LizardByte/Sunshine/blob/master/docs/configuration.md#network)

本机检查通过后，用实际客户端完成桌面远控和首次串流连接。只有客户端出画面、出声且输入正常，才能确认这台主机的捕获、网络策略和控制路径可用。
