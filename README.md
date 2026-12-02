# MatchDesk

MatchDesk 把远程桌面和游戏串流放进同一个设备列表。远控使用 RustDesk，串流使用 Moonlight 客户端连接 Sunshine 主机。

| 客户端 | 游戏串流 |
| --- | --- |
| iPhone、iPad | 内嵌 Moonlight，支持局域网和可选的 Tailnet |
| Android | 内嵌播放器提供预览，兼容构建可调用外部 Moonlight |
| Windows | 客户端预览随包提供 Moonlight Qt |
| macOS、Linux | 调用已安装的 Moonlight Qt |

各平台的远控、串流和主机限制见[平台支持](docs/matchdesk-platforms.md)。

## 试用

1. 从 [桌面与 Android 预览构建](https://github.com/Maximora-byte/matchdesk/actions/workflows/matchdesk-client-preview.yml)获取测试产物。iPhone 和 iPad 共用一个 IPA，需签名后安装。[iOS 与 iPadOS 构建指南](docs/ipad-moonlight-prototype.md)
2. 在目标电脑上配置远控主机。要串流游戏，在电脑上启动 Sunshine。[Windows 主机安装](docs/windows-host-setup.md) · [无人值守主机设置](docs/matchdesk-unattended.md)
3. 在 MatchDesk 添加目标电脑。远控使用电脑的 RustDesk ID，首次串流需要在 Sunshine 完成 PIN 配对。[客户端使用指南](docs/match-all-desk-client.md)

## 开发与反馈

开发主线为 `prototype/matchdesk-brand`。[克隆、构建和提交检查](docs/matchdesk-development.md) · [提交 MatchDesk 问题](https://github.com/Maximora-byte/matchdesk/issues/new/choose)

## 上游项目与许可

MatchDesk 基于 [RustDesk](https://github.com/rustdesk/rustdesk) 和 [Moonlight](https://moonlight-stream.org/)，通过 [Sunshine](https://github.com/LizardByte/Sunshine) 提供游戏串流。上游的构建、Docker 和目录结构说明见 [RustDesk 项目文档](https://github.com/rustdesk/rustdesk#readme)。[GNU AGPL v3 许可证](LICENCE)
