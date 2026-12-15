# MatchDisplay · Windows x64

MatchDisplay 用已安装且已连接的 MTT 虚拟显示器临时替代实体桌面。仅针对硬件标识为 Root\MttVDD 或 MttVDD、显示器路径为 DISPLAY\MTT1337 的唯一可用设备。程序不安装驱动，不创建设备，不调用 USB 虚拟屏的驱动控制接口。初次使用请保持真实屏幕可用，并预留第二个控制入口。

## 快捷键随登录启动

Host 0.5.6 安装时不会注册任务。在实体屏正常使用时打开「本机串流 → 虚拟显示器与编码 → 启用显示快捷键」。临时试用不会创建任务。如果试用后已有临时控制器，请先恢复实体屏并停止快捷键，再点启用。

- 任务名为 `MatchDesk.DisplayHotkeys.<用户 SID>`。仅在对应用户交互登录时运行，使用普通权限，无唤醒、解锁或定时切屏触发器。进程异常失败后间隔一分钟重试，最多三次。主动停止不会重启。
- 已有手动配置的 `MatchDisplayHotkeys` 任务或启动文件夹中的 `MatchDisplay.lnk` 时保留原配置。要迁移时先按 F11 恢复，确认快照已清除，停止旧版快捷键并备份停用原启动项，再启用新版。不要同时启动两份控制器。
- 升级前恢复实体屏并停止安装目录的控制器，升级完成后重新启用。正常停止会撤销当前账户的受管任务。若进程已退出但仍有任务，可在确认没有待恢复布局后从开始菜单选择 “MatchDesk - Disable display hotkeys at sign-in”。卸载前每个已启用的账户都须完成停用。任务与程序路径不匹配时不会删除。
- 控制器异常退出时原有监护进程会尝试恢复实体屏，登录任务不会自动重新息屏。

## 首次使用

1. 先在原控制器按 Ctrl+Alt+F11 恢复真实屏幕，再正常退出旧控制器。旧控制器工作时不要直接终止进程或删除其恢复文件。
2. 将 MTT 设备留在已连接、未扩展到桌面的状态。用当前交互用户运行以下 PowerShell 命令。请在程序所在目录执行，命令中的 start 是常驻入口，不要阻塞等待它退出。

```powershell
$exe = (Resolve-Path .\MatchDisplay.exe).Path
& $exe check 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw '未通过显示布局预检' }
Start-Process -FilePath $exe -WindowStyle Hidden -ArgumentList start
& $exe status | Out-String
```

3. 确认 status 首行包含 mttController=True 后，用 `& $exe trial | Out-String` 发起 30 秒试用。若需 2560×1600、120 Hz，请先运行 check120，再使用 trial120。只有在远端画面与输入正常、现场实体屏确已熄灭后，才执行 `& $exe confirm | Out-String` 确认保留。未确认时由独立进程请求恢复。计时从激活前启动监护进程时开始，实际可确认时间略短于 30 秒。可在另一窗口用 `& $exe watch 45 | Out-Host` 按秒查看状态。
4. 使用 Ctrl+Alt+F11 或 `& $exe on | Out-String` 结束。待 active=False、snapshot=False 且实际屏幕布局正确后再关闭程序或更新安装。如果仅恢复到内屏，重新接好原显示器，再按 F11。

## 接口

普通远控和 Sunshine 可共用当前交互会话的同一块 MTT 桌面。先在主机试用目标分辨率，确认串流和输入都正常后再保留。控制器不会改写 Sunshine 已指定的捕获输出，也不会打开普通远控的「隐私模式 2」。请让两个客户端都选择当前活动桌面。若 Sunshine 已单独配置显示器切换规则，请先核实其目标，避免覆盖此布局。

新增两种 iPad 横屏比例的 SDR 试用模式，分别为 2420×1668 60 Hz 和 2560×1920 60 Hz（4:3）。新安装的受管驱动配置会列出两者，控制器仍以 Windows 实际验证结果为准。升级保留已有配置，不会自动替换手工驱动。若缺少对应模式，可继续使用 4K60 或 1600p120。外部驱动请通过原管理工具配置并重新预检。

| 参数 | 行为 |
|---|---|
| 无参数、start | 安装版注册当前用户的快捷键任务并请求运行，便携版只在当前会话运行。发现遗留快照时先尝试恢复 |
| session | 只在当前会话运行，不新增任务 |
| unpin | 控制器停止且没有待恢复快照时撤销当前用户的受管启动项 |
| status | 查询当前显示和守护状态。第一行格式为 `mttController=True trial=False active=True`，后续显示当前布局与 snapshot=True/False。active 仅代表唯一活动输出为 MTT；不表示 HDR、物理隐私或远控已验收 |
| dump | 查询可用及已激活的 CCD 路径、PnP 标识、首选模式及候选数 |
| check、check120 | 仅使用 SDC_VALIDATE 预检布局。check 将 120 Hz 作为可选项，check120 要求 4K60 及 1600p120 均通过。预检不能代替真实试切或 HDR 验证 |
| checkipad、checkipad43 | 要求实体屏可恢复、4K60 及指定 iPad 比例均通过。旧常驻程序不支持新命令，请先恢复实体屏、退出旧程序再试 |
| trialipad、trialipad43 | 30 秒试用 iPad 11 和 iPad 4:3，不提供免确认入口 |
| watch [秒数] | 仅查询，默认 30 秒，可指定 1–3600 秒。标准输出需用管道接收 |
| trial、trial120 | 分别试用 3840×2160 60 Hz、2560×1600 120 Hz，未确认时自动回退 |
| trialhdr、trial120hdr | 使用相同的 30 秒保护试用对应 HDR 模式 |
| confirm | 确认当前试用并取消倒计时。普通输入、远控断开或重新连接不会发起恢复 |
| off、off120 | 直接独占 4K60 或 1600p120，不计时。Ctrl+Alt+F10 对应 off |
| offhdr、off120hdr | 请求对应 HDR 模式，仅在 MTT 独占且系统报告支持 HDR 时调用 HDR 设置，要求回读 HDR 活跃且至少 10 bpc |
| on | Ctrl+Alt+F11 的命令入口。恢复原布局 |
| rescue | 不依赖热键或命令队列，直接尝试恢复当前用户保存的布局 |
| quit | 请求控制器先恢复再退出。请检查状态和日志确认结果 |

status、dump、check、check120 可以指定一个尚不存在的输出文件路径，默认写标准输出。退出码 0 表示查询成功或命令已递交，事件递交成功不保证屏幕切换成功。1 表示执行或验证失败，2 表示参数错误，3 表示旧版冲突或控制器未就绪，4 表示当前状态不接受该命令。应用集成时使用独立进程启动 start，短命令运行后轮询 status，尤其要检查 trial 标志、实际尺寸、刷新率和 hdr 状态。

## 显示与恢复

- status 第四行的 ipadProfiles 表示控制器能否接收 iPad 试用命令，installed 表示检测到设备或已有驱动配置，foreign 表示存在其他活动虚拟屏或混合布局。check 另行列出各模式验证结果。旧版没有第四行，不能推断其支持新命令。
- 本版控制器和独立监护进程共同持有 Windows 会话内的虚拟屏占用标记。普通远控的新增虚拟屏、隐私模式 2 和受管驱动变更会检查此标记。已激活的旧版 MTT 桌面也会阻止新客户端重复创建虚拟屏。恢复入口保持可用。第三方程序和旧版服务不遵循此标记。

- 激活前保存实体屏的原始模式、输出信号、方向、桌面坐标以及适配器和显示器身份。仅提交一次指定目标模式的切换，不保存临时拓扑到系统数据库。回读验证不会允许 1080p 作为中间切换步骤。操作系统或驱动自行产生的过渡画面不受程序控制。
- 默认请求 SDR。10 bpc 取决于 MTT 驱动配置和系统回读，程序不会将 8 bpc 宣称为 10 bpc，也不强制串流端编码格式。HDR 设置不写入实体显示器。
- 独占期间由独立子进程监测常驻程序是否异常退出。普通输入和远控断开不触发恢复。若两个进程同时被终止或系统掉电，再次运行 start 或 rescue 会尝试恢复。Windows 关机、驱动卡死或用户会话不可用时无法保证立即恢复。
- 快照保存在 `%LOCALAPPDATA%\MatchDisplay\layout.mtt.bin`。恢复时按设备标识重新绑定，允许源 ID 改变；核对布局与输出信号并延时复核，通过后才删除快照。完整恢复失败时若当前在虚拟屏或无活动路径，尝试仅点亮能与快照匹配的原内屏并保留快照。不会根据数据库猜测新的外接屏。外来虚拟屏、无法识别的输出或缺失的恢复快照可能阻止切换。
- `%LOCALAPPDATA%\MatchDisplay\events.log` 保留原来的 plug True、settled、plug False、restored 事件。已有 Watch-MatchDisplayWallpaper.ps1 在运行时由其自行处理。若没有该脚本，只有存在 `pause-wallpaper.flag` 时才使用内置壁纸联动。它只向同用户、同会话且签名验证为 Skutta Software GmbH 的已运行 wallpaper64.exe 发送 -control stop/play；仅恢复记录中同一 PID 和启动时间的进程。它不会主动启动未运行的 Wallpaper Engine。

## 编译

使用 Windows x64 的 .NET Framework 4.8 自带编译器，两个源文件一起编译，运行时无需额外 DLL。

```powershell
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:x64 /optimize+ /out:MatchDisplay.exe /r:System.Windows.Forms.dll /r:System.Management.dll /r:Microsoft.CSharp.dll MatchDisplay.cs WallpaperLink.cs HotkeyTask.cs
```
