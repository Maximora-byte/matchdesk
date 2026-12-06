# MatchDesk iPad 真机验收

使用目标版本的 iPad 客户端、Windows 主机和 Sunshine。每次验收记录日期、测试人、客户端版本与提交 SHA、IPA 的 SHA-256、iPad 型号与系统版本、Windows 版本、主机端版本、Sunshine 版本、显卡驱动、显示输出以及输入外设。用测试画面和测试文件执行。每项标记通过、失败或待测，并保存对应日志、截图或录屏。

## 1. 安装

从 [MatchDesk Releases](https://github.com/Maximora-byte/matchdesk/releases) 获取待验收版本的 IPA，或从指定提交的 [MatchDesk iOS and iPadOS IPA](../.github/workflows/ipad-prototype.yml) 运行记录下载产物。安装之前核对产物的提交和 SHA-256。当前仓库的 IPA 工作流产出未签名包。

| 安装方式 | 步骤 | 通过标准 | 记录字段 |
| --- | --- | --- | --- |
| Sideloadly 与免费 Apple ID | 按官网要求准备 Sideloadly 和设备驱动。用 USB 连接并解锁 iPad，在设备上确认信任此电脑。在 Sideloadly 选择该 iPad 和 IPA，填写 Apple ID，点击 Start 并在工具中完成认证。按设备提示信任开发者，在「设置 → 隐私与安全性 → 开发者模式」启用后重启并确认。从主屏幕启动 MatchDesk。免费签名有效期为 7 天，在到期前重新签名，或用同一 Apple ID 和 Bundle ID 配置自动刷新。 | iPad 能启动指定版本并进入连接页。刷新后可再次启动。 | Sideloadly 版本、Bundle ID、安装时间、到期日、重签结果、启动截图。 [Sideloadly FAQ](https://sideloadly.io/faq) · [Apple 开发者账户](https://developer.apple.com/help/account/basics/about-your-developer-account) |
| 付费 Apple Developer 账号与 CI 签名 | 在 Apple Developer 后台登记测试 iPad、App ID 和签名证书，并为该设备生成匹配的描述文件。由管理员在具备签名能力的 macOS CI 中导入签名材料，归档并导出供已注册设备使用的 Development 或 Ad Hoc IPA。下载并核对签名产物后，用 Xcode 或 Apple Configurator 安装到登记的 iPad。按系统要求启用开发者模式，随后启动应用。 | 已注册设备能安装并启动本次 CI 的指定构建。 | CI 运行链接、导出方式、Bundle ID、描述文件到期日、签名产物 SHA-256、启动截图。 [Apple 的设备分发说明](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices) · [启用开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) |

## 2. 阶段 0 四项

`build-output/phase0-29f629945/baseline.json` 是旧版本的准备快照。顶层 `checkedAt`、`release`、`commit` 标识快照，`windowsGpu` 和 `nvencPreparation` 记录主机及编码预检，`appleMobileDeviceService`、`usbmuxConnectedDeviceCount`、`appleUsbDeviceCount`、`windowsAppleSigningIdentities` 记录当时的设备与签名准备，`transferSource` 记录源文件路径、字节数、SHA-256 和小文件数量，`pendingReason` 记录当时的阻塞原因。下表沿用快照的四个验收字段，值为 `null` 时表示该快照中待测。按本次构建单独记录结果，并在每项附上时间、状态、证据路径和失败或待测原因。

保留现有 Wi-Fi、WAN 和 VPN。用主机的 LAN 地址在线测试，通过会话路由信息和两端日志确认实际使用 LAN 直连。仅在已有无 WAN 的独立实验网络中另跑离线变体，缺少该环境时将离线变体单独标记待测。

| 验收字段 | 步骤 | 通过标准 | 记录字段 |
| --- | --- | --- | --- |
| `firstPairingAndReconnect` | 用主机的 LAN 地址分别完成 RustDesk 首次连接认证和 Sunshine PIN 配对。退出并冷启动客户端，然后分别结束会话再重连。另测用户自行配置的 RustDesk 节点，核对日志里的实际目标。在可停用的专用测试节点上验证节点不可用时的提示和 LAN 直连。 | 两种协议均能通过 LAN 完成首配、冷启动连接和重连，日志与实际连接目标一致。自配节点可用时连接到配置的目标，专用测试节点不可用时有可辨认的故障提示且 LAN 直连仍可用。 | 协议、在线 LAN 和独立离线变体各自的结果、配置与实际连接目标、首配及重连时间、路由证据、节点不可用提示、输入外设。 |
| `stream20Minutes` | 在支持目标帧率的 iPad 上，用同一段动态测试画面逐档连续串流 20 分钟。开启性能浮层并保存全程统计。需要测端到端输入延迟时，用高速摄影记录样本。 | 每个实测档平均渲染 FPS ≥ 目标的 95%，丢帧率 ≤ 1%，会话持续到 20 分钟完成。 | 预设、分辨率、目标与平均渲染 FPS、平均接收 FPS、丢帧率、解码时间、编码器、卡顿时间点、温升、采样方式。若测输入延迟，附 P50/P95。 |
| `ipadFileTransfer` | 从设备卡开独立文件会话。发送和接收各测试一份 1 GiB 文件及含中文名的 1,000 个小文件，按相对路径比对源和目标端的 SHA-256 清单。再测同名覆盖、磁盘空间不足和传输中断。 | 大文件字节数和 SHA-256 一致，小文件 1,000 个全部存在、名称正确且逐个 SHA-256 一致。同名覆盖按选择执行，空间不足和中断时提示清楚，并可按界面恢复或重传。 | 方向、源及目标路径、字节数、文件数、两端 SHA-256 清单、耗时、覆盖结果、错误提示与重试结果。 |
| `sunshineCaptureAfterPrivacySwitch` | 按 [MatchDesk Windows 防窥](matchdesk-windows-privacy.md) 配置测试输出。在虚拟输出和实体屏显示可区分的测试画面，从 iPad 开始串流，切换防窥并观察全部实体屏和 iPad。结束会话后检查恢复，再用一次非正常断开验证恢复路径。 | 隐私生效期间实体屏无远端桌面内容，iPad 捕获指定输出并仍能操作。关闭防窥和断开后恢复原主屏、布局和现场输入；需要重连时，按提示可恢复正确画面。 | 物理与虚拟输出标识、切换前后显示拓扑、Sunshine 捕获目标和日志、现场观察、远端输入、恢复耗时及重连结果。 |

## 3. 新交互

设备列表准备两台可连接的测试设备，其中一台已配置 Sunshine。窄屏滚动用例可在 iPhone 或 iPad 分屏下执行。每项沿用本次验收的构建信息并附操作证据。

| 验收项 | 步骤 | 通过标准 | 记录字段 |
| --- | --- | --- | --- |
| 单击选中与双击连接 | 在设备列表单击设备 A，确认详情更新后双击 A。在上次使用过串流或文件的设备 B 上重复。 | 单击只更新设备高亮和详情。双击仅发起一次该设备的 RustDesk 远程桌面连接。 | 客户端和输入方式、设备标识、卡片上次模式、实际连接模式、会话启动次数。 |
| 选中后自动滚动 | 在窄屏滚到设备列表，使详情卡离开可见区，再选另一台设备。 | 视图自动滚到选中设备的详情，卡片和高亮对应同一设备。 | 视窗尺寸、方向、文本大小、选中前后录屏。 |
| 记住上次模式 | 从两台设备的详情卡分别启用不同连接模式。结束会话并冷启动 MatchDesk，单击重新选中设备，检查卡片上高亮的模式并点击该模式。 | 详情卡为每台设备恢复各自上次使用的模式，点击对应模式按钮能建立对应会话。 | 设备标识、上次模式、重启后的高亮位置、卡片按钮实际发起的协议。 |
| 预设一键切换 | 对已配置串流的设备记录防窥、手柄映射、触控板、编码和显示模式。在卡片内切换办公及游戏预设，各启动一次串流。 | 卡片即时更新预设摘要。实际应用对应的分辨率、帧率、码率和 HDR，其他已记录设置保持原值。 | 切换前后摘要、各档参数、原有设置的前后值、性能浮层截图。 |
| 从远程桌面切换到串流 | 连接已配对的设备，在远程桌面工具栏点「切换到串流」。 | 启动同一设备的 Sunshine 串流并能操作，可从串流返回。 | RustDesk ID、Sunshine 主机标识、切换和返回结果。 |
| Sunshine 配对取消、错误 PIN 与重试 | 对尚未配对的测试设备发起串流。PIN 弹窗出现后先取消，再从设备卡发起新的配对请求。在 Sunshine 网页的最新请求中输入错误 PIN，记录提示及客户端退出路径。回到 MatchDesk 后重试，在最新请求中输入当前正确 PIN 并启动串流。 | 取消后返回 MatchDesk。错误 PIN 被拒绝，失败提示可返回 MatchDesk，客户端可以发起新请求。正确 PIN 能完成配对并启动串流。 | 取消和失败后的界面、Sunshine 请求时间与日志、重试结果、串流启动证据。 |
| 串流工具条淡出与恢复 | 关闭 VoiceOver，建立串流。工具条可见时停止触控，用录屏计时。淡出后在串流画面轻点一次。 | 工具条空闲约 4 秒淡出，轻点一次恢复且按钮可用。 | 系统版本、录屏时间戳、淡出耗时、首次点击后工具条状态。 |
| VoiceOver 下工具条常驻 | 开启 VoiceOver 后建立串流，静置超过 4 秒，再逐个移动无障碍焦点。 | 工具条持续可见，控件能获得焦点、朗读并操作。 | VoiceOver 状态、等待时长、焦点顺序、朗读和操作结果。 |
| 简体与繁体 | 分别用简体中文和繁体中文冷启动，查看连接页、串流工具条、菜单、提示及 VoiceOver。 | 两种语言显示各自的词形，关键文案可读且无英文回退，设备名等动态内容保持正确。 | Flutter 与系统语言、各页面截图、异常或回退文本。 |
| 隐私屏保启动与恢复 | 使用新版 iPad 客户端和 Windows 被控端，安装 MatchDesk Host，并为本次远程桌面会话授予键盘和隐私模式权限。打开 iPad 远程桌面底部操作菜单，在「切换到串流」之后选择「启动隐私屏保」。另从 Windows「MatchDesk Host → 本机防窥屏保」启动，分别测试默认纯黑和通过「选择本机图片…」保存的 PNG 或 JPEG。保持一条已建立的 Sunshine 串流用于观察，现场检查每个物理屏，最后在主机按本机 `Esc` 退出。 | 默认纯黑时各实体屏遮住桌面，自定义图片按比例居中，留空区域为黑色。既有 Sunshine 串流继续捕获原本的桌面，iPad 仍能操作。本机按 `Esc` 后遮罩解除，实体屏恢复显示和操作。 | 启动入口、会话权限、纯黑和图片的现场证据、Sunshine 串流前后画面与输入结果、`Esc` 恢复时间。 [Windows 防窥](matchdesk-windows-privacy.md) |
