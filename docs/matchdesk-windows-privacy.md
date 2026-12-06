# MatchDesk Windows 防窥

## 本机防窥屏保

在 Windows MatchDesk 打开「设置 → 隐私屏保」，点击「启动隐私屏保」。屏保在当前 Windows 桌面上显示遮罩，并请求 Windows 将遮罩排除在捕获画面之外。键鼠仍可操作遮罩下的桌面。按本机 `Esc` 退出，或者等待 30 分钟自动退出。Windows 报告显示分辨率变化时也会退出。

屏保默认为纯黑。点击「选择屏保图片」可保存本地磁盘上的 PNG 或 JPEG，支持 32 MiB、最长边 8192 像素和总像素 3200 万以内的图片。MatchDesk 将副本保存到当前 Windows 用户的本地应用数据目录。下次开启屏保时，各屏幕将按比例居中显示图片，留空区域为黑色。点击「使用纯黑屏保」可移除副本。图片缺失或损坏时也会使用纯黑。

在 iPad 的 MatchDesk 远程桌面中，打开底部操作菜单，选择「启动隐私屏保」。新版 Windows 被控端随主程序提供屏保，也兼容已安装的 MatchDesk Host 屏保。Windows 被控端必须授予本次会话键盘和隐私模式权限。屏保使用 Windows 登录用户保存的图片。

此功能适用于 Windows 10 2004 及以上版本，不需要安装虚拟显示器或重启 Sunshine。它属于本机视觉遮挡。启用后请同时确认现场屏幕出现遮罩、iPad 串流仍能看到桌面。Windows 安全桌面、其他置顶窗口和部分全屏应用可能盖过遮罩。切换 Windows 虚拟桌面后，新桌面可能直接显示。

可从普通 Windows PowerShell 做一次 10 秒试用。

```powershell
$screensaver = Join-Path $env:ProgramFiles 'RustDesk Windows Host\Show-PrivacyScreensaver.ps1'
& $screensaver -DurationSeconds 10
```

## 从 MatchDesk Host 打开显示设置

进入开始菜单的 MatchDesk Host，选择「串流显示设置」。核对并填写 Sunshine 显示设备列表中的虚拟显示器 ID，再选择防窥或扩展屏。应用时会要求管理员授权并重启本安装包管理的 Sunshine，先结束正在进行的串流。可以在同一窗口撤销 MatchDesk 写入的配置。

## RustDesk 远控隐私画面

1. 在被控 Windows 的 RustDesk 安全设置允许隐私模式。用 iPad 连接后，在远控工具栏打开隐私模式。可用模式取决于被控端的系统版本、服务与显示驱动。
2. 使用含 MatchDesk 隐私图片补丁的 Windows 预览构建时，可在本机的 `WindowInjection.dll` 同目录放置 `matchdesk-privacy.png`。图片仅用于被控 Windows 的隐私覆盖层，支持最长边不超过 4096 像素、文件不超过 4 MiB 的 PNG。缺失或无法解码时沿用 RustDesk 内置画面。需要纯黑时可以使用纯黑 PNG。
3. 先结束远控会话，再退出并重开该主机程序，让隐私渲染程序重新加载图片。文件由被控端用户本地放置，控制端仍使用 RustDesk 既有权限和工具栏。

Windows 主机联装包会保留当前 RustDesk 或安装官方发行版。自定义图片依赖 MatchDesk 预览构建的 Windows 隐私渲染组件。

## Sunshine 只保留虚拟屏

1. 在被控 Windows 确认可用的虚拟显示器已安装，或已接入可独立使用的 HDMI 虚拟显示器插头。在 Sunshine 中确认该输出可捕获，从 Sunshine 启动日志中找到对应的显示设备 `device_id`。请核对设备名和显示设置，确保所选 ID 对应你打算用于远程的输出。
2. 结束正在运行的串流，从管理员 Windows PowerShell 启用配置。将示例 GUID 替换成真实虚拟显示器的 ID。

```powershell
$privacyTool = Join-Path $env:ProgramFiles 'RustDesk Windows Host\Set-StreamPrivacy.ps1'
& $privacyTool -VirtualDisplayId '39b658f1-2a7e-43c8-bd5d-7d3afd24cc73'
Restart-Service SunshineService
```

这会为 MatchDesk 安装器管理的 Sunshine 配置指定输出，请求在串流期间只启用该显示器，并在全部客户端断开后恢复显示设置。工具遇到其他主动配置的同名显示选项会要求先核对，配对和其余配置保留。当前 Sunshine 在显示切换失败或延迟时可能继续尝试串流，因此这个配置属于实验性防窥。处理敏感内容前应实际确认现场屏幕已隐藏内容。 [Sunshine 的显示设备选项](https://docs.lizardbyte.dev/projects/sunshine/v2026.914.233613/md_docs_2configuration.html#dd_configuration_option) · [Sunshine 显示应用逻辑](https://github.com/SunshineStream/Sunshine/blob/v2026.914.233613/src/display_device.cpp#L773-L815)

```powershell
& $privacyTool -Status
& $privacyTool -Disable
Restart-Service SunshineService
```

状态查询只读取配置。停用会移除 MatchDesk 写入的配置块。使用 `-RestartSunshine` 应用或停用时，若服务重启失败，工具会尝试原子恢复修改前的配置，再重启服务。正式使用前，应在现场观察实体屏幕的同时从 iPad 检查串流，并实测断网、驱动更新或显示器热插拔后能否恢复。建议在另一台设备保留独立的 RustDesk 连接用于恢复。

[严格隔离预览的构建和现场验收步骤](../packaging/sunshine-strict/README.md)包含会话启停、断线和服务恢复测试。

## 在 iPad 显示独立扩展屏

使用 `-Mode Extend` 可以让 Sunshine 激活并捕获指定虚拟屏，同时保留现有实体输出。把该虚拟屏在 Windows 显示设置里设为「扩展」并核对它可独立显示窗口。结束正在运行的串流后应用配置，再从 iPad 打开同一主机的游戏串流。

```powershell
& $privacyTool -VirtualDisplayId '39b658f1-2a7e-43c8-bd5d-7d3afd24cc73' -Mode Extend
Restart-Service SunshineService
```

这是通过已配置的独立 Windows 显示输出和 Sunshine 串流实现的副屏路径。分辨率、刷新率、HDR 和触控映射取决于驱动、Moonlight 和主机的实际显示配置。首次用系统显示器标识以及窗口拖动、键鼠和触控各测一次。可改回 `-Mode Privacy` 让串流期间只启用指定屏，或用 `-Disable` 恢复由 Sunshine 原有配置决定显示输出。
