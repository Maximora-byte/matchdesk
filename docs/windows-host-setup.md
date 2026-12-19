# MatchDesk Windows 主机安装包

使用 Windows x64 的 `MatchDesk-Windows-x64-Setup.exe` 安装 MatchDesk。安装包包含 Sunshine 串流引擎和内置 Tailnet 节点。已有的远控服务器和设备配置仍由 MatchDesk 使用。

完整主机安装在未检测到 RustDesk 时下载并验证官方 1.5.5 x64 MSI。检测到已有安装时保留原程序和服务配置，避免覆盖自建服务器设置。仅安装串流组件时不会下载 RustDesk MSI。

### Sunshine 构建依赖

Host 0.5.6 随包提供 Sunshine Windows AMD64 Lite 预发布版 `v2026.1214.917`。构建时先下载官方 ZIP 和对应提交的 GPL 许可证。下载失败时改从 [MatchDesk 依赖归档](https://github.com/matchallcode/matchdesk/releases/tag/deps-sunshine-v2026.1214.917) 获取同一文件。任一文件与 `packaging/windows-host/payloads.json` 中的 SHA-256 不符，构建即停止。使用 `Build-WindowsHost.ps1 -SunshineArchive <本地 ZIP 路径>` 可复用已下载的压缩包，仍会验证摘要并下载许可证。

归档内的 `Sunshine-source-0ed8e0576.tar.gz` 对应 [上游源码和构建脚本](https://github.com/SunshineStream/Sunshine/tree/0ed8e057611873a73e74a2e8653c4405a074b518)。如需子模块，请克隆上游，检出该提交后执行 `git submodule update --init --recursive`。安装目录中的 `Sunshine-SOURCE.txt` 也包含这些步骤。更新预发布版时请同时归档原版 ZIP、许可证、源码和校验清单，并同步安装脚本中的固定摘要。严格显示实验包独立维护。

## 4K 虚拟显示器与硬件编码

Build 77 的 Windows x64 安装包已包含 Host 0.5.6。在「本机串流 → 虚拟显示器与编码」中启用显示快捷键后，登录时可自动恢复快捷键。仍使用 Build 76 的用户需单独升级主机组件至 Host 0.5.6。请在恢复实体屏后升级，详见[快捷键与登录任务](../packaging/windows-host/Display4K/README.md)。主机包随附 MTT 26.12.3、安装辅助工具和许可证，普通安装不会改变显示器或编码设置。

1. 保持实体屏可用，退出正在运行的串流，恢复其他虚拟屏工具并停止旧热键程序。需要虚拟屏时选择安装驱动。已存在的外部 MTT 配置会保留。请勿同时启用 RustDesk 隐私模式 2 和独立虚拟屏。
2. 在支持的 Intel 主机上选择「使用 Intel Quick Sync」。这会重启 Sunshine，检查 HEVC 编码器是否可用，失败时尝试恢复原配置。已有手动编码设置时需先在 Sunshine 检查。此选项不会改变普通远控的编码器或其他应用的显卡选择。
3. 在虚拟屏下拉框选择 3840×2160 60 Hz 或 2560×1600 120 Hz。按需启用 HDR 和 Wallpaper Engine 联动。点击「试用 30 秒」会暂时关闭实体屏，请通过另一个控制入口确认远端画面和输入正常，再选「保留虚拟屏」。没有确认时独立监护进程会请求恢复。无法看到画面时按 Ctrl+Alt+F11。
4. 快捷键在当前用户的控制器运行期间有效。Ctrl+Alt+F10 直接使用 4K60 SDR，Ctrl+Alt+F11 恢复原布局。保留虚拟屏后，键鼠操作和远控断开不会触发恢复。若外屏被拔掉，请接回原屏并重试恢复。
5. 在控制端的设备卡片选择同档位串流预设。两档均使用 HEVC、80 Mbps、默认 SDR。可自选 AV1；HDR 需要两端的 10 位编码、解码和显示能力。Windows 内置播放器可请求 YUV 4:4:4，是否启用取决于协商结果，网络带宽需求会提高。若只有普通远控，在远控显示设置中单独选择图像质量、帧率和编解码器。

移除组件前先恢复实体屏、停用显示快捷键，再按需还原编码设置和移除由本程序安装的虚拟屏。移除不会删除外部 MTT、驱动仓库或用户备份。详见[显示器工具说明](../packaging/windows-host/Display4K/README.md)。

## 一次授权，后台运行

1. 打开 MatchDesk，选择 **本机串流 → 设置串流**，确认 Windows 管理员提示。
2. 点 **登录 Tailscale**，在浏览器把这台电脑加入手机和平板所用的 Tailscale 网络，然后返回 MatchDesk。
3. 在 iPhone 或 iPad 的 MatchDesk 中用 Windows 页面显示的 **ID** 添加设备，打开 **使用 Tailscale 进行游戏串流**，填入同页的串流地址。
4. 手机开始串流并显示配对码后，在 Windows MatchDesk 点 **输入配对码**。首次配对会引导设置本机串流管理账号。选择手机的配对请求，填入手机显示的配对码。

MatchDesk Host 随安装包提供独立的内置 Tailnet 节点，Windows 无需另装 Tailscale。节点在开机时启动，重新安装会复用保存在 `%ProgramData%\MatchDeskTailnet` 的设备身份。授权过期后可从同一个入口重新登录。已有独立 Tailscale 客户端可以并存，其地址与内置节点地址各自独立。

内置节点按 Tailnet 访问规则接收默认 GameStream 端口上的 TCP 和 UDP，并转发至本机 Sunshine。Sunshine 的管理页始终通过本机入口打开。该节点使用 Sunshine 默认端口组，运行 RustDesk ID 远控仍使用原有路径。 [Tailscale tsnet 文档](https://tailscale.com/docs/features/tsnet)

验收时，在 Windows 的独立 Tailscale 服务停止后，从不同网络的 iPhone 或 iPad 连接内置节点地址，检查 PIN 配对、画面、声音和操作输入。重启 Windows 后用同一地址再次连接。

卸载会移除主机入口、内置节点服务和该安装包管理的 Sunshine 服务及规则。内置节点身份、RustDesk、已安装的独立 Tailscale 及应用配置会保留。

## 统一客户端的本机诊断

在 Windows 主机以普通权限执行，可取回版本化 JSON，供统一客户端或安装验收工具读取。

```powershell
$hostTools = Join-Path $env:ProgramFiles 'RustDesk Windows Host'
& (Join-Path $hostTools 'Open-Host.ps1') -Diagnostics
```

诊断分别记录 RustDesk 的安装和服务状态、Sunshine 的服务状态和本机默认 GameStream 端口的响应，以及 Tailscale 状态和已连接时的 Tailnet IPv4。即使本机 GameStream 有响应，仍要从实际客户端验收配对、连接路径、画面、音频和输入。对外分享诊断时，Tailnet IPv4 属于组网信息。

## 严格 Sunshine 候选预检

默认安装继续使用官方 Sunshine。准备独立实验构建时，可以用以下工具核对候选文件字节与可信构建记录中的 SHA-256 是否一致，确认它是 x64 Windows PE 可执行文件。

```powershell
& (Join-Path $hostTools 'Test-StrictSunshineCandidate.ps1') -BinaryPath $candidateExe -ExpectedSha256 $trustedBuildHash
```

预检结果只代表文件身份和架构。严格防窥发布还需要在匹配的虚拟显示器上验证实体屏隐藏、客户端出画面、拓扑变化时停止发送与恢复；安装资格和严格防窥验证状态在预检输出中均为未通过。 [严格 Sunshine 实验说明](../packaging/sunshine-strict/README.md)

## 构建和验证

在 Windows 上准备 Go（版本见 `packaging/windows-tailnet/go.mod`）和 Inno Setup 6.4.3 后，运行 `packaging/windows-host/Build-WindowsHost.ps1 -IsccPath <ISCC.exe>`。输出在 `dist/windows-host`。GitHub Actions 在一次性 Windows runner 上验证安装、自动启动、重复安装和卸载。真实 Tailnet 入网、PIN 配对及硬件串流需要用实际设备验收。

无人值守验收时，先在 Windows 重启未登录的情况下通过 RustDesk 连上。在进入正常桌面会话后，检查游戏串流的画面、音频和输入。锁屏或物理显示器断开时的捕获取决于 GPU、驱动和当前会话。 [完整验收流程](matchdesk-unattended.md)

## 显示恢复配对候选预检

准备同一轮验收使用的 RustDesk 和 Sunshine x64 可执行文件，并从各自可信构建记录获取 SHA-256 和声明的所有权协议版本。安装目录或本仓库的 `packaging/windows-host` 目录都可运行：

```powershell
& (Join-Path $hostTools 'Test-DisplayRecoveryCandidatePair.ps1') `
  -RustDeskPath $rustDeskCandidate -RustDeskSha256 $trustedRustDeskSha256 `
  -SunshinePath $sunshineCandidate -SunshineSha256 $trustedSunshineSha256 `
  -DeclaredOwnerProtocol matchdesk-display-owner-v1
```

保留输出的配对哈希，把它和实际开机运行的两个程序的构建记录一起存入验收笔记。预检读取文件并校验 x64 PE 格式，输出中的协议版本来自构建人员的声明。共享所有权、接管与断线恢复由后续真机验收确认。

## 共享显示所有权试验

从同一 `verify/windows-paired-display-trial` 提交的运行下载 RustDesk 和 Sunshine 两个工件。将各自的 GitHub 工件解包到单独目录，使用运行页的完整提交 SHA 核对两份清单和文件。下面的工具会读取 Sunshine ZIP 内的主程序与服务包装器，验证后再解开该 ZIP。

```powershell
$pair = & .\packaging\windows-host\Test-DisplayRecoveryTrialArtifacts.ps1 `
  -RustDeskArtifactDirectory $rustDeskArtifactDir -SunshineArtifactDirectory $sunshineArtifactDir `
  -ExpectedSourceCommit $verifiedGitCommit | ConvertFrom-Json
Expand-Archive -LiteralPath $pair.sunshineArchive -DestinationPath $sunshineLabDirectory
$rustDeskCandidate = $pair.rustDeskPath
$trustedRustDeskSha256 = $pair.rustDeskSha256
$sunshineCandidate = Join-Path $sunshineLabDirectory $pair.sunshineEntry
$trustedSunshineSha256 = $pair.sunshineSha256
```

在专用的 x64 Windows 验收主机上，先准备已声明支持 `matchdesk-display-owner-v1` 的两套构建。RustDesk 候选可执行文件需要直接支持 `--service` 和 `--server`，不能依赖启动时切换到另一个可执行文件。保留可信构建的两个 SHA-256。使用管理员 Windows PowerShell 运行仓库中的初始化和暂存工具。

```powershell
& .\packaging\sunshine-strict\Initialize-DisplayRecoveryScope.ps1
$trial = & .\packaging\windows-host\Stage-DisplayRecoveryTrial.ps1 `
  -RustDeskPath $rustDeskCandidate -RustDeskSha256 $trustedRustDeskSha256 `
  -SunshinePath $sunshineCandidate -SunshineSha256 $trustedSunshineSha256 |
  ConvertFrom-Json
```

工具在受保护范围验证 ACL、取得显示锁并核对两个构建。它先暂存并重新哈希 RustDesk 镜像，再发布 `console.trial`。已有试验文件、待恢复记录或已注册的 RustDesk／MatchDesk 服务时会拒绝暂存。普通安装包的服务设置继续按现有流程处理。

验收主机可以用输出的服务名和命令行注册手动启动的试验服务。仓库生成的原生 RustDesk 候选件默认使用 RustDesk 服务名。若兼容定制构建声明使用 MatchDesk，暂存时传入 `-ServiceName MatchDesk`。服务启动后，配对 Sunshine 构建会验证现场运行的 LocalSystem 服务、控制台子进程和进程创建时间。再按照[严格 Sunshine 真机验收](../packaging/sunshine-strict/README.md#真机验收)测试显示接管和恢复。

```powershell
New-Service -Name $trial.serviceName -BinaryPathName $trial.serviceImageCommand -StartupType Manual
Start-Service -Name $trial.serviceName
```
