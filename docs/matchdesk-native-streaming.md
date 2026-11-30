# MatchDesk Android 与桌面串流编辑

在远程电脑卡片打开「串流设置」。设置只保存在这台设备的档案里。保持「默认」时，继续采用 Moonlight 原来的设置。支持分辨率、帧率、码率、编解码、触控模式和手柄 AB／XY 交换。桌面另有全屏、无边框和窗口选项。

- **Windows、macOS、Linux** 使用已安装的 Moonlight Qt。MatchDesk 在启动 Sunshine 的 `Desktop` 应用时传入当前档案的选项。配对和密钥由 Moonlight 保管。兼容范围以 Moonlight Qt 4.2.1 已接受的参数为基线，实际可用的编码和帧率还受设备影响。 [Qt 4.2.1 命令行源码](https://github.com/moonlight-stream/moonlight-qt/blob/v4.2.1/app/cli/commandlineparser.cpp)
- **Android 内置预览** 从设备卡片连接 Sunshine，首次输入配对 PIN 后在 App 内选应用和播放。它按会话应用分辨率、帧率、码率、编码、触控模式和手柄按键设置。使用异地私网地址前，需要让 Android 接入对应私网。兼容构建继续提供外部 Moonlight 和配置清单。
- **iPhone、iPad** 继续使用已集成的 Moonlight 和原生会话控件。

## 内置播放与编辑的实施顺序

1. **Android 原生串流**。预览构建将固定版本的 Moonlight Android 作为库编译，使用私有 Activity 接入配对、MediaCodec、Surface、音频和输入。首次使用内置引擎需要在 Sunshine 配对，应用独立保存主机证书。后续再将触控布局编辑器和 Android 的 App 内私网接入纳入验收。
2. **桌面首个内置预览**。先在 Windows 用固定版本的 Moonlight 流传输内核和 SDL/硬件解码路径，做受 MatchDesk 启停管理的播放进程。通过可验证的本机 IPC 交换状态、统计和输入。画面接入 Flutter 桌面纹理时优先用 D3D11 共享纹理，避免每帧复制到 Dart。
3. **桌面适配**。macOS 和 Linux 分别增加 IOSurface/Metal 和 DMA-BUF 纹理接入。共享同一套档案、指标和停止语义。不同操作系统的解码、输入与 HDR 能力分别判定。
4. **验收**。在每个平台分别实测配对、1080p60 起播、键鼠与手柄、前后台切换、断网恢复、退出后输入释放。添加拖动布局后再验证旋转或窗口缩放前后的输入坐标。只有画面和控件都留在 MatchDesk 中运行时，才标记该平台的播放器已嵌入。
