# MatchDesk macOS／Linux 防窥屏保

## Linux 独立工作区预览

这条路径针对有 Xorg 图形桌面的 Linux。现场显示器显示指定 PNG，串流指向单独运行的、无物理输出的 Xvfb 工作区。工作区应用应由命令启动，并保持前台运行。Sunshine 仅通过该工作区的 X11 显示连接抓屏，使用软件编码。窗口隔离依赖不同的 X11 服务器和各自的授权文件。现有桌面、RustDesk 和标准 Sunshine 服务保留原配置。 [X.org Xvfb 说明](https://www.x.org/releases/X11R7.7/doc/man/man1/Xvfb.1.xhtml) · [Sunshine X11 抓屏](https://github.com/SunshineStream/Sunshine/blob/v2026.914.233613/src/platform/linux/misc.cpp#L1285-L1290)

在目标 Linux 主机上准备官方包 Sunshine、Xvfb、xauth、x11-utils、dbus-run-session、PyGObject 和 GTK 3，以及要用的 X11 应用。通过普通桌面账号运行以下命令，将路径换成自己的 PNG。预览仅允许启动 `xterm`、`xmessage`、`xclock` 这类独立 X11 应用，给子进程提供独立 D-Bus、XDG 配置、数据、缓存和运行目录。浏览器等会复用已运行实例的软件应等待独立用户或沙箱方案。图片最长边为 4096 像素，文件上限为 4 MiB。

```bash
/usr/bin/python3 packaging/unix-host/linux-private-workspace.py \
  --wallpaper /path/to/wallpaper.png -- xterm
```

进程退出、现场关闭屏保或显示器拓扑变化时，启动器会结束本次独立工作区。该环境适合先用另一台客户端验证隔离，暂采用只看画面的模式，关闭 Sunshine 键鼠、手柄、原生触控和系统声音以避免全局设备注入。可选的 `--bind 100.x.y.z` 给该主机的 Tailnet 地址提供串流，默认仅监听回环接口。验证时用系统 Moonlight 添加独立工作区地址和端口，配对后从远端分别检查本地屏保、独立应用画面及断开时的恢复。当前版本需在原生 Linux 桌面和 Moonlight 上实测软件编码、配对及多屏行为。 [Sunshine 绑定地址及输入配置](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2configuration.html)

原有 RustDesk 会话仍会查看其原本捕获的主桌面。把需要隔离的窗口启动在独立工作区，并从该工作区的 Sunshine 地址连接。此功能的边界是图形会话隔离，普通应用账号仍具有本机账户权限。

## macOS 当前范围

macOS 原有 RustDesk 防窥通过显示器 Gamma 把本地输出置黑。启用时要求所有在线显示器都完成置黑，无法保存某个显示器 Gamma 时会撤销已应用的部分。当前 RustDesk 视频抓屏使用 `CGDisplayStream`。构建里的 `screencapturekit` 选项用于音频，视频路径尚无可指定要排除窗口的过滤器。自定义图片需要先让视频采集明确使用能排除指定窗口的 `SCContentFilter`，并验证多屏、热插拔和后端切换；本版在 Mac 保留系统黑屏方案。 [Apple 屏幕采集窗口排除接口](https://developer.apple.com/documentation/ScreenCaptureKit/SCContentFilter/init(display:excludingWindows:))
