# MatchDesk Android 与桌面串流编辑

在远程电脑卡片打开「串流设置」。设置只保存在这台设备的档案里。保持「默认」时，继续采用 Moonlight 原来的设置。支持分辨率、帧率、码率、编解码、触控模式和手柄 AB／XY 交换。桌面另有全屏、无边框和窗口选项。

- **Windows、macOS、Linux** 使用已安装的 Moonlight Qt。MatchDesk 在启动 Sunshine 的 `Desktop` 应用时传入当前档案的选项。配对和密钥由 Moonlight 保管。兼容范围以 Moonlight Qt 4.2.1 已接受的参数为基线，实际可用的编码和帧率还受设备影响。 [Qt 4.2.1 命令行源码](https://github.com/moonlight-stream/moonlight-qt/blob/v4.2.1/app/cli/commandlineparser.cpp)
- **Android** 可以在 MatchDesk 内保存和复制设置清单。打开外部 Moonlight 后手动应用清单，原有地址复制和启动操作继续可用。官方 Android 版的串流设置是应用私有偏好，官方清单中的设置和串流活动也没有向第三方提供这些参数的入口。 [Android 应用清单](https://github.com/moonlight-stream/moonlight-android/blob/master/app/src/main/AndroidManifest.xml) · [Android 串流配置源码](https://github.com/moonlight-stream/moonlight-android/blob/master/app/src/main/java/com/limelight/preferences/PreferenceConfiguration.java)
- **iPhone、iPad** 继续使用已集成的 Moonlight 和原生会话控件。

## 内置播放与编辑的实施顺序

1. **Android 原生串流**。固定 Moonlight Android 源码版本，先为 MatchDesk 私有 Activity 接入配对、编码协商、MediaCodec、Surface、音频和输入。将每台主机的参数作为该次会话输入，触控层直接读取布局。把内置播放器放在可单独测试的构建变体，保留已安装 Moonlight 的启动路径。首次使用内置引擎需要单独配对，独立保存它的凭据。
2. **桌面首个内置预览**。先在 Windows 用固定版本的 Moonlight 流传输内核和 SDL/硬件解码路径，做受 MatchDesk 启停管理的播放进程。通过可验证的本机 IPC 交换状态、统计和输入。画面接入 Flutter 桌面纹理时优先用 D3D11 共享纹理，避免每帧复制到 Dart。
3. **桌面适配**。macOS 和 Linux 分别增加 IOSurface/Metal 和 DMA-BUF 纹理接入。共享同一套档案、指标和停止语义。不同操作系统的解码、输入与 HDR 能力分别判定。
4. **验收**。在每个平台分别实测配对、1080p60 起播、键鼠与手柄、前后台切换、断网恢复、退出后输入释放。添加拖动布局后再验证旋转或窗口缩放前后的输入坐标。只有画面和控件都留在 MatchDesk 中运行时，才标记该平台的播放器已嵌入。
