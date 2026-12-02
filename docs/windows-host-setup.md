# MatchDesk Windows 主机安装包

安装包适用于 Windows x64。它从固定的官方发布地址下载缺少的组件并核对 SHA-256，首次安装缺少组件时需要联网。已有的 RustDesk 不会被替换，上海服务器和设备配置继续由原客户端使用。第一次在新电脑上装 RustDesk 时，请在客户端导入自己的服务器配置。

## 一次授权，后台运行

1. 运行 `MatchDesk-Host-x64-Setup.exe`，允许安装程序注册后台服务。
2. 在开始菜单打开 **MatchDesk Host**。如果 Tailscale 显示需要登录，打开它的托盘客户端并完成官方浏览器登录。应用会显示可供串流客户端使用的 Windows Tailnet IPv4。
3. 点 Sunshine 的本机管理页按钮。首次使用新管理实例时，创建自己的管理员账号。在 MatchDesk 的主机信息中保存 Windows Tailnet IPv4，用 Sunshine 管理页完成首次 PIN 配对。

MatchDesk Host 会显示 RustDesk 服务和 Tailscale 无人值守状态。已有 Tailscale 安装可以在日常 Windows 用户下确认启用无人值守。RustDesk 的永久密码和服务在原应用中设置，已有身份和服务器配置由原应用保留。

后台服务随后会自动启动，并复用 Tailscale 设备身份和 Sunshine 的配对记录。由安装包管理的 Sunshine 服务会在异常退出后尝试自动恢复。设备授权过期或手动退出账号后，需要再次授权。 [Tailscale 无人值守说明](https://tailscale.com/docs/how-to/run-unattended)

新装的 Sunshine 服务使用官方服务程序。串流防火墙规则仅面向检测到的 Tailscale 接口，管理页保留在本机。检测不到组网接口时，安装流程保留本机管理访问，可在接口出现后再次运行安装包。已有 Sunshine 服务继续使用自己的配置和防火墙规则。

卸载会移除主机入口及该安装包管理的 Sunshine 服务和规则。RustDesk、Tailscale 及已保存的配置会保留。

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

在 Windows 上准备 Inno Setup 6.4.3 后运行 `packaging/windows-host/Build-WindowsHost.ps1 -IsccPath <ISCC.exe>`。输出在 `dist/windows-host`。GitHub Actions 在一次性 Windows runner 上验证安装、自动启动、重复安装和卸载。真实 Tailnet 入网、PIN 配对及硬件串流需要用实际设备验收。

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
