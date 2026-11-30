# MatchDesk 高级功能拟定方案

2026 年 11 月 30 日核对了网易官网会员页及当日上线公告。网易公告的上线时间是 12 月 1 日中午 12 点。官网当前对比表把不限分辨率的高清和基础防窥列在免费档，VIP 增加原画、高帧率、真彩与 HDR、码率控制、自定义屏保、扩展显示、多设备和高级中转，SVIP 额外提供全球节点。 [网易上线公告](https://uuyc.163.com/blog/20261130-wqsdw.html) · [网易会员权益表](https://uuyc.163.com/membership/)

按官网免费与付费列**实际不同**的项目计，共 16 项。10 项是可以自研的产品能力，4 项可通过自有中转实现同类功能，2 项由运营流程提供。这里的复用与开发判断指功能，画质、容量、覆盖范围和客户响应要单独验收。

| 范围 | 官网差异项 | MatchDesk 方案和可验证条件 |
| --- | --- | --- |
| 客户端与主机 10 项 | 原画、高帧率、真彩/HDR、自定义码率、移动端键鼠外设、自定义按键映射、副屏/虚拟屏/超级屏、多屏控多屏、自定义屏保、多通道多控多 | 复用 Sunshine、Moonlight 和 RustDesk。按会话协商编解码和输入能力。虚拟显示托管、多屏独立输入、按键编辑/模板库、屏保捕获隔离、设备并行布局由 MatchDesk 开发。先做原创新手模板和导入导出，逐步扩展游戏适配。 |
| 中转 4 项 | 文件高速中转、端口映射高速中转、手动选择远控中转、全球远控节点 | 保留上海的 ID 服务和默认路由，按传输类型选择自有出口。RustDesk 会话中继和游戏串流中继各自测量及标识。先设一个可回退节点验证，再决定跨区扩容。 |
| 运营 2 项 | 人工客服优先、内测优先 | 可实现工单优先队列和独立测试发布渠道。工单时效与人力、覆盖时间及服务目标有关。 |

## 1. 严格防窥和自定义屏保

- Windows 先用明确登记的独立虚拟屏，拒绝空拓扑、实体屏仍激活、显示身份未匹配及查询错误。把验证放在 Sunshine 的启动、恢复及输出路径。上线验收需要按显示切换、显示器热插拔、切换设备与故障恢复检查。仅在录像逐帧及实体屏实测完成后开放对应硬件的严格模式。
- macOS 保留现有黑屏。自定义覆盖层必须与视频捕获实现协商，优先验证 ScreenCaptureKit 对覆盖窗口或专用应用的明确过滤。成功启动和复核实际过滤器后才展示屏保。旧捕获后端继续使用已有黑屏能力。Linux 先验收独立虚拟会话和实体会话的分离，逐个扩展 X11 与 Wayland 合成器。 [ScreenCaptureKit 捕获过滤](https://developer.apple.com/documentation/screencapturekit/sccontentfilter)

## 2. 编辑器、画质和多屏

- Android 与 Windows/macOS/Linux 共用按主机保存的设置。现有 Moonlight Qt 可通过版本核对后的会话参数启动，Android 官方 App 的配置入口暂由用户应用。后续把 Android 的 Moonlight Activity、解码和控制接入同一 App，再做 Qt 视频和输入会话集成。每个平台都能从旧档案升级，失败时保留已能使用的启动入口。
- 第一批验收 1080p60 和 4K60，以显示实际接收帧率、解码、丢帧和 RTT 为验收依据。对支持的主机和客户端逐项增加 4K120、高刷、HDR、4:4:4。144 帧和 500 Mbps 作为可验证设备的上限选项。4:4:4、HDR、高刷须分别测量，再验证能否同时开启。 [Moonlight](https://moonlight-stream.org/) · [Moonlight Qt 画质设置源码](https://github.com/moonlight-stream/moonlight-qt/blob/master/app/gui/SettingsView.qml) · [RustDesk 真彩配置](https://rustdesk.com/docs/en/self-host/client-configuration/advanced-settings/#i444)
- 先让副屏独立打开窗口并正确输入，再增加旋转、缩放、分辨率、独立高刷和多屏布局。多控多先做多主机独立并发，验收一次断线不会影响其他设备。同一主机并发控制应显示控制者并按主机端授权仲裁。

## 3. 中转与海外

- 连接页显示直连或实际中继路径、所用区域和观测吞吐。保留局域网和可用点对点路径，提供手动区域及自动回退。RustDesk Server Pro 官方文档提供独立 hbbr 和按地区路由。游戏串流的 UDP 走独立的组网和中继能力，分别记录直连、Peer Relay 及 DERP 表现。 [RustDesk 中转](https://rustdesk.com/docs/en/self-host/rustdesk-server-pro/relay/) · [Tailscale 连接类型](https://tailscale.com/docs/reference/connection-types)
- 500 Mbps 连续传输 1 小时约产生 225 GB 单向负载，另有协议开销。用实际的国内与跨境线路做晚高峰测量，先验证 RTT、丢包、吞吐、断线回退和单会话流量，再采用按区域扩容。高速文件业务与实时游戏分开限流，避免大文件压满交互通道。
- 云电脑和云硬盘以独立产品评估，当前会员权益对比表的差异统计未纳入这两项。
