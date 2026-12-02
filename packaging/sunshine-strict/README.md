# Windows Sunshine 严格显示隔离预览

这里提供 Sunshine 源码补丁、Windows 显示状态探测器和策略测试。MatchDesk 主机安装包保留官方 Sunshine，安装包中的实验性防窥继续使用原有显示配置逻辑。使用严格隔离需要独立构建并验证本补丁的 Sunshine。

## 构建与检查

1. 从 [Sunshine 上游](https://github.com/SunshineStream/Sunshine)检出标签 `v2026.914.233613` 对应的提交 `63d35f702ee9e362e43263742981836ec0710384`。按上游 Windows 构建流程准备该提交的子模块、MSVC、Windows SDK 和编码依赖。
2. 从 Sunshine 根目录对本目录的 `sunshine-v2026.914.233613.patch` 执行 `git apply --check --whitespace=error` 后再应用，并将 `matchdesk_strict_display.h` 、`matchdesk_display_owner.h` 和 `matchdesk_trial_host.h` 复制到 Sunshine 的 `src` 目录。
3. 初始化 Sunshine 子模块，并在 `third-party/libdisplaydevice` 中应用 `libdisplaydevice-6e9722f-topology-recovery.patch`。该补丁固定对应 `6e9722f89103320c948dc1199066c9e17a69e88a`。 确认 `third-party/Simple-Web-Server` 位于 `546895a93a29062bb178367b46c7afb72da9881e`，再在该子模块中应用 `simple-web-server-546895a-request-socket.patch`。
4. 编译 Sunshine 的完整 Windows 发行目标。策略测试使用 Win32 `User32` 和 `Advapi32`，配套流水线还验证文件原子替换、显示布局的写入顺序和请求所属的 TLS 套接字。

在 Windows 的 Visual Studio x64 开发者命令提示符，可以从本目录构建单独的只读探测器和测试。

~~~powershell
$lib = 'C:\path\to\Sunshine\third-party\libdisplaydevice'
cl /nologo /std:c++20 /EHsc /W4 /I "$lib\src\common\include" strict_display_probe.cpp `
  "$lib\src\common\file_settings_persistence.cpp" "$lib\src\common\logging.cpp" `
  user32.lib advapi32.lib bcrypt.lib shell32.lib ole32.lib uuid.lib
cl /nologo /std:c++20 /EHsc /W4 strict_display_tests.cpp user32.lib advapi32.lib
.\strict_display_tests.exe
~~~

Windows 构建流水线提供 `matchdesk-sunshine-paired-trial-x64` 候选产物。它包含 Sunshine 自带的便携 ZIP 和 `sunshine-candidate.json`。清单记录 MatchDesk 的准确提交、两个上游固定提交、ZIP、主程序及服务包装程序的 SHA-256。ZIP 保留上游打包的资产和运行时文件。流水线解包并运行 `sunshine.exe --version`，只验证程序加载和版本，没有注册或启动服务。配对部署仍需现场验收。

## 主机配置

在有图形登录会话的测试主机上，预先配置一个已获信任的虚拟显示器，让它成为唯一活动的显示输出。探测器要求 Windows 将它标记为 `DISPLAYCONFIG_OUTPUT_TECHNOLOGY_INDIRECT_VIRTUAL`，会报告显示器接口路径和 GDI 捕获名称。部分虚拟显示驱动会模拟 HDMI 或报告为间接有线输出，它们会被拒绝。

用 Sunshine 的启动日志核对 `device_id` 与探测器给出的 GDI 名称对应。仅在运行此补丁构建时写入下面的配置，粘贴探测器给出的十六进制设置行，再填入实际显示器 ID。Windows 接口路径里的 `#` 在 Sunshine 配置中属于注释，所以配置使用十六进制表示。启动前备好独立远程恢复入口。

~~~ini
matchdesk_strict_display = required
matchdesk_strict_monitor_path_hex = REPLACE_WITH_HEX_FROM_THE_PROBE
output_name = {01234567-89ab-cdef-0123-456789abcdef}
capture = ddx
dd_configuration_option = disabled
~~~

`matchdesk_strict_display = disabled` 恢复常规配置流程。预览模式只读取显示状态，显示切换和恢复由操作者在结束串流后单独处理。显示拓扑无法确认、虚拟屏身份不一致、存在额外活动目标或无法获取 Windows 会话显示状态时，补丁拒绝新的 `/launch` 与 `/resume`。选屏和捕获恢复会核对实际 GDI 源。输出线程不发送验证失败时的帧并停止相应会话，无图像更新期间控制线程也检查拓扑。

## 让串流会话管理显示布局

在补丁构建上，把已批准的虚拟屏设为 Windows 扩展屏，确认它与实体屏各自显示不同内容。保留上面的显示器 ID、监视器接口路径与 `capture = ddx`，应用下列设置。

~~~ini
matchdesk_strict_display = managed
dd_configuration_option = ensure_only_display
dd_config_revert_on_disconnect = enabled
dd_config_revert_delay = 0
dd_resolution_option = disabled
dd_refresh_rate_option = disabled
dd_hdr_option = disabled
~~~

受管理模式仅支持由 Windows 服务以 LocalSystem 身份启动到当前物理控制台的 Sunshine。在安装该预览构建后，用管理员 Windows PowerShell 运行本目录的 `Initialize-DisplayRecoveryScope.ps1`。它在 ProgramData 创建 `MatchDeskDisplayRecovery`，只授予 LocalSystem 和内置管理员访问权限。启用前结束旧的受管理串流，确认旧构建已经恢复显示布局及清除原配置目录中的 `display_device.state`。

Sunshine 在空闲时只读取显示设备列表。每次要改变显示拓扑时，它先独占控制台恢复范围，在持有锁时重新读取恢复状态并核对虚拟屏。已有同一后端的待恢复记录时，本次请求只恢复并要求客户端重试。内核在进程退出时释放文件句柄，已写入的所有者记录会保留。进程先发布 `console.owner`，再在同一目录写入 `sunshine.state`，最后改变显示拓扑。重启后只会重放 Sunshine 所拥有的记录。成功恢复并清除快照后，才会清除所有者记录并释放文件锁。遇到其他所有者、损坏记录或不可验证的路径时，服务会保留记录并拒绝更改显示布局。记录和驱动状态应由本机管理员检查，恢复前保留本机输入渠道。

受管理模式每次只允许一个待建立或正在运行的串流。管理范围是活动显示输出的拓扑，分辨率、刷新率和 HDR 配置在 Windows 上预设。Sunshine 切换布局前核对已批准的虚拟屏仍处于活动状态、GDI 捕获源一致且没有镜像到其他目标。在切换前，Sunshine 将显示拓扑恢复记录写入同目录临时文件并刷到磁盘，再原子替换恢复文件。写入失败、旧记录仍待恢复或记录无法读取时，启动请求失败。切换成功后确认该虚拟屏是唯一活动目标，再允许启动。捕获和发送帧时沿用严格模式的检查。显示准备、编码器初始化或启动失败，以及 RTSP 握手超时，都会请求恢复原布局。已连接的会话断开时，Sunshine 根据断开恢复设置还原。服务重启后 Sunshine 使用保存在磁盘上的显示状态重试还原。

受管理模式用于只有 Sunshine 的独立 Windows 测试主机。它会在变更显示布局前拒绝已注册的 RustDesk 或 MatchDesk 服务，包括已停止的服务，以及当前运行的已知同名程序。无法读取服务或进程状态时也会拒绝。已开始的会话定期复查，发现冲突会结束会话并请求恢复原布局。可以用 `strict_display_probe.exe --check-managed-host` 预检。

该准入检查覆盖已知服务和可执行文件名。改名后的便携程序、Windows 显示设置和驱动热插拔仍可能改变布局，串流会继续依据显示拓扑检查停止输出。两套远控的共享所有权与崩溃恢复仍待实现。需要共享的版本应在变更前持久保存布局，只有记录的所有者可重放恢复，成功还原后才释放所有权。

验收期间保留本机恢复入口。在串流结束后使用 RustDesk 隐私模式或其他显示布局工具。遇到持续恢复失败时，接回已断开的显示器，检查 Sunshine 日志，并在 Windows 显示设置里恢复布局。

## 可选的受管理扩展屏

预览 Sunshine 可在串流期间激活指定的虚拟显示器，同时保留当前实体主屏。沿用上文的受保护恢复目录、虚拟显示器 ID 和设备接口路径，只把显示模式改为 `extend`，并使用 `ensure_active`。

~~~ini
matchdesk_strict_display = extend
matchdesk_strict_monitor_path_hex = REPLACE_WITH_HEX_FROM_THE_PROBE
output_name = {01234567-89ab-cdef-0123-456789abcdef}
capture = ddx
dd_configuration_option = ensure_active
dd_config_revert_on_disconnect = enabled
dd_config_revert_delay = 0
dd_resolution_option = disabled
dd_refresh_rate_option = disabled
dd_hdr_option = disabled
~~~

Sunshine 在持有 Windows 控制台锁时先核对配置中的虚拟输出及实体主屏，再保存可恢复的拓扑记录。启用后要求虚拟屏使用独立显示源，实体主屏保持原有目标。仅在此时允许采集指定输出。串流期间若主屏或虚拟输出改变，会停止会话并走已验证的恢复流程。已镜像到实体屏的虚拟显示器需要先在 Windows 中改为独立扩展屏。

使用普通串流请求打开该扩展屏。预览不会在扩展屏模式发布严格防窥状态，显式要求主机防窥的请求会在改屏前被拒绝。已有的 `Set-StreamPrivacy.ps1 -Mode Extend` 继续作为常规 Sunshine 扩展配置使用。

### 配对主机试验

默认遵循上述独立主机要求。管理员可以在专用测试机上显式批准实现同一显示恢复协议的 MatchDesk 控制端服务。受保护目录中使用固定文件名 `MatchDesk.exe`，先完成并校验文件，再原子写入无 BOM 的 ASCII 文件 `console.trial`，最后启动批准的服务。

~~~text
matchdesk-display-owner-v1-trial
这里替换为 64 位小写 SHA-256
~~~

只能存在一个 `MatchDesk` 或 `RustDesk` 服务，服务命令为 `"<作用域绝对路径>\MatchDesk.exe" --service`。Sunshine 每次检查运行的 LocalSystem 服务及其当前物理控制台中的同映像直接子进程，核对批准后的创建时间以及由匹配的 RustDesk 主机写出的实时能力记录 `console.host`。另行启动的同名程序、旧进程、哈希或权限不符、以及缺失的实时记录都会关闭配对入口。候选预检的输出用于比对文件身份，批准文件和实时能力记录必须各自成立。验收中应覆盖两个协议都连接、任一持锁时另一方改屏被拒绝、释放后切换控制，以及两种后端各自的崩溃恢复。

候选产物还包含只读的 `matchdesk-display-probe.exe`。在试验 Sunshine 使用的同一 LocalSystem 物理控制台中运行 `--check-paired-host`。返回 0 表示已验证批准映像、运行服务及实时主机能力。返回 1 会区分控制台作用域不可验证或实时配对未通过。它只读取状态，不更改显示拓扑。原有 `--check-managed-host` 对独立 Sunshine 主机保留，其结果用于检查已知的竞争服务和进程。

托管 Windows 的 live paired admission 检查使用固定来源的两端产物和只读探针。只有 runner 能让 LocalSystem 进程在当前 Windows 控制台查询到活动 CCD 输出时，它才注册并启动沙箱 RustDesk 服务。网络被阻断，Sunshine 不启动。检查比较准入前后的 CCD 路径与模式，并在 job 摘要里区分正向准入和 runner 无可用控制台。

## 真机验收

对受管理模式，先检查实体屏和虚拟屏可分别显示独立窗口。连接时现场确认实体屏熄灭，iPad 显示指定虚拟屏。分别测试正常退出、杀死 iPad 应用、握手中断、重启 Sunshine 服务和竞争连接。每次检查主屏、屏幕排列和输入恢复。

依次验证合规虚拟屏可从已配对客户端启动及恢复串流，错误显示 ID、活动实体屏、克隆显示、系统显示 API 不可用时两类请求都被拒绝。串流中重新启用实体显示器、断开并恢复虚拟屏、锁屏、切换用户以及重启显示驱动，需要分别观察主机屏幕、客户端、连接日志和输出停止时机。

这套实现基于系统查询结果，查询与驱动配置之间没有硬件级原子边界。实际驱动、捕获与高帧率时的表现仍需在目标机器验证。测试通过前，实体显示器物理断开是对敏感画面更直接的隔离。

## 串流端防窥确认

已配对的 HTTPS `/serverinfo` 在主机配置严格防窥时返回 `MatchDeskPrivacyPolicy=strict`。这个字段用于识别主机配置。客户端可以在 HTTPS `/launch` 或 `/resume` 请求中携带 `matchDeskRequirePrivacy=1`。若主机未配置严格模式，会在启动应用和改变显示设置之前拒绝请求。

通过最后一次虚拟输出检查、并获准启动或恢复的会话会收到 `MatchDeskPrivacyState=active`。客户端应在验证所配对的主机证书、并收到当前会话的成功确认后显示状态。严格模式的捕获路径继续在运行中检查拓扑。
