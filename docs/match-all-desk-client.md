# Match ALL Desk 统一客户端

设备列表是远程桌面、文件、终端、网络唤醒和游戏串流的共同入口。每台电脑保留各自的 RustDesk ID、Sunshine 地址和画质参数。客户端继续使用本机原有的 RustDesk 服务器配置，上海服务地址、公钥和设备配对资料由原有机制管理。

## 客户端分工

| 平台 | 远控与文件 | 游戏串流 |
| --- | --- | --- |
| iPhone、iPad | App 内 RustDesk 会话 | App 内 Moonlight。主机运行 Sunshine。可用内置 Tailnet，也可用局域网。 |
| Android | App 内 RustDesk 会话 | 启用内置播放器的构建可在 Match ALL Desk 内配对、播放和应用设备档案。兼容构建沿用外部启动。 |
| Windows | App 内 RustDesk 会话 | 统一预览从设备卡片启动随包提供的 Moonlight Qt 播放窗口，传入已保存的串流档案。 |
| macOS、Linux | App 内 RustDesk 会话 | 从同一台设备卡片启动已安装的 Moonlight Qt，传入已保存的兼容参数。 |

移动版作为主控使用。Windows、macOS、Linux 主机负责无人值守。iPhone 和 iPad 使用内置 Tailnet 或局域网。Android 局域网串流使用系统网络，异地私网地址要求 Android 已接入对应网络。

## 设备与会话验收

1. 从已有版本升级，确认原有设备、上海配置和已保存的串流及唤醒设置可继续使用。
2. 保存两台主机，切换选择后分别打开桌面和串流。核对两端均连接到所选设备。
3. 分别用 iPhone、iPad、Android 手机和 Android 平板对同一台主机打开桌面，再切换到游戏串流。分别验证局域网与 Tailnet。核对主机实际收到的分辨率、帧率及码率请求，并查看接收和呈现指标。
4. 结束串流后确认键鼠和触控按键已经释放。退出 App、锁屏、断网和重连后再验证会话状态及输入。
5. 在使用独立虚拟屏的 Windows 测试主机上验收显示恢复。严格防窥用单独编译的候选主机，依据实体屏和客户端同步观察校验。 [严格显示隔离方案](../packaging/sunshine-strict/README.md)

## 高级能力交付顺序

首批验收覆盖手机和平板上的 1080p60。第二批验证 Android 掌机、兼容的 Chromebook、Steam Deck 和 Windows 掌机，随后扩展独立副屏、严格防窥和并发会话。高帧率、色彩组合和更高码率按具体主机、显卡、解码器和屏幕开放。 [实施计划](superpowers/plans/2026-11-30-matchdesk-advanced.md) · [Android 与桌面启动路径](matchdesk-native-streaming.md)
