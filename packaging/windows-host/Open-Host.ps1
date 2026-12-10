param([switch]$Diagnostics, [switch]$TailnetLogin)

function Get-ServiceExecutable([string]$ImagePath) {
    $expanded = [Environment]::ExpandEnvironmentVariables($ImagePath)
    if ($expanded -match '^\s*"([^"]+\.exe)"' -or $expanded -match '^\s*([^"]+?\.exe)(?:\s|$)') {
        return $Matches[1]
    }
}

function Get-InstalledExecutable([string]$Product, [string]$FileName, [string]$ServiceName) {
    $serviceKey = "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName"
    $servicePath = Get-ServiceExecutable (Get-ItemPropertyValue -LiteralPath $serviceKey -Name ImagePath -ErrorAction SilentlyContinue)
    if ($Product -eq 'RustDesk' -and $servicePath -and (Test-Path -LiteralPath $servicePath -PathType Leaf)) {
        return $servicePath
    }
    $locations = @(
        if ($servicePath) { Split-Path -LiteralPath $servicePath }
        if ($Product -eq 'RustDesk') {
            $registryKeys = @(
                'HKLM:\SOFTWARE\RustDesk\InstallState\RustDesk'
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\RustDesk'
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{54E86BC2-6C85-41F3-A9EB-1A94AC9B1F93}_is1'
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\{54E86BC2-6C85-41F3-A9EB-1A94AC9B1F93}_is1'
            )
            Get-ItemPropertyValue -LiteralPath $registryKeys -Name InstallLocation -ErrorAction SilentlyContinue
        }
        foreach ($root in @($env:ProgramW6432, $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
            if ($root) { Join-Path $root $Product }
        }
    )

    foreach ($location in $locations) {
        $path = Join-Path $location $FileName
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            return $path
        }
    }
}

function ConvertFrom-MatchDeskTailnetStatus([string]$Json) {
    $result = [pscustomobject]@{ State = 'Unavailable'; IPv4 = '' }
    try {
        $status = ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    } catch {
        return $result
    }
    if ($status.state -in 'NeedsLogin', 'NeedsMachineAuth', 'Starting', 'Stopped', 'Running') {
        $result.State = $status.state
    }
    $address = $null
    if ($result.State -eq 'Running' -and
        [Net.IPAddress]::TryParse([string]$status.ipv4, [ref]$address) -and
        $address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork) {
        $bytes = $address.GetAddressBytes()
        if ($bytes[0] -eq 100 -and ($bytes[1] -band 0xC0) -eq 64) {
            $result.IPv4 = $address.ToString()
        }
    }
    return $result
}

function Invoke-MatchDeskTailnet([ValidateSet('status', 'login')][string]$Command, [int]$TimeoutMilliseconds = 2000) {
    $executable = Join-Path $PSScriptRoot 'MatchDeskTailnet.exe'
    if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) { return $null }

    $process = [Diagnostics.Process]::new()
    $process.StartInfo.FileName = $Executable
    $process.StartInfo.WorkingDirectory = Split-Path -LiteralPath $Executable
    $process.StartInfo.Arguments = $Command
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true
    try {
        [void]$process.Start()
        $output = $process.StandardOutput.ReadToEndAsync()
        [void]$process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutMilliseconds)) {
            $process.Kill()
            return $null
        }
        if ($process.ExitCode -eq 0) {
            return $output.GetAwaiter().GetResult()
        }
        return $null
    } catch {
        return $null
    } finally {
        $process.Dispose()
    }
}

function Get-MatchDeskTailnetStatus {
    ConvertFrom-MatchDeskTailnetStatus (Invoke-MatchDeskTailnet 'status')
}

function Get-MatchDeskTailnetLoginUrl([string]$Url) {
    $address = $null
    if ([uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$address) -and
        $address.Scheme -ceq 'https' -and $address.Host -ceq 'login.tailscale.com' -and
        $address.IsDefaultPort -and -not $address.UserInfo) {
        return $address.AbsoluteUri
    }
}

function Open-MatchDeskTailnetLogin {
    Add-Type -AssemblyName System.Windows.Forms
    try {
        $reply = Invoke-MatchDeskTailnet 'login' -TimeoutMilliseconds 15000
        $login = ConvertFrom-Json -InputObject $reply -ErrorAction Stop
        if ($login.state -eq 'Running') { return }
        $url = Get-MatchDeskTailnetLoginUrl $login.url
        if (-not $url) { throw 'Tailnet authorization is unavailable.' }
        Start-Process -FilePath $url -ErrorAction Stop
    } catch {
        [void][Windows.Forms.MessageBox]::Show(
            '无法打开 Tailnet 授权页。请确认内置 Tailnet 服务正在运行，然后重试。', 'MatchDesk Host')
    }
}

function Test-SunshineGameStreamEndpoint {
    try {
        $request = [Net.WebRequest]::Create('http://127.0.0.1:47989/serverinfo')
        $request.Proxy = $null
        $request.AllowAutoRedirect = $false
        $request.Timeout = 1500
        $request.ReadWriteTimeout = 1500
        $response = $request.GetResponse()
        try {
            if ($response.StatusCode -ne [Net.HttpStatusCode]::OK) { return $false }
            $settings = [Xml.XmlReaderSettings]::new()
            $settings.CloseInput = $true
            $settings.MaxCharactersInDocument = 65536
            $reader = [Xml.XmlReader]::Create($response.GetResponseStream(), $settings)
            try {
                [void]$reader.MoveToContent()
                return $reader.Name -ceq 'root' -and $reader.GetAttribute('status_code') -ceq '200'
            } finally {
                $reader.Dispose()
            }
        } finally {
            $response.Dispose()
        }
    } catch {
        return $false
    }
}

function Get-MatchDeskHostDiagnostics {
    $rustDeskPath = Get-InstalledExecutable 'RustDesk' 'RustDesk.exe' 'RustDesk'
    $rustDeskService = Get-Service -Name 'RustDesk' -ErrorAction SilentlyContinue
    $sunshineServices = @(Get-Service -Name 'SunshineService', 'SunshineSvc' -ErrorAction SilentlyContinue)
    $tailnet = Get-MatchDeskTailnetStatus

    [pscustomobject]@{
        schemaVersion = 1
        rustDesk = [pscustomobject]@{
            installed = [bool]$rustDeskPath
            serviceRunning = $rustDeskService.Status -eq 'Running'
        }
        sunshine = [pscustomobject]@{
            serviceRunning = 'Running' -in $sunshineServices.Status
            localGameStreamResponds = Test-SunshineGameStreamEndpoint
            tcpPort = 47989
            strictPrivacyVerified = $false
            nativePairingSupported = Test-Path -LiteralPath (Join-Path $PSScriptRoot 'sunshine-local-cert.pem') -PathType Leaf
        }
        tailnet = [pscustomobject]@{
            state = $tailnet.State
            ipv4 = if ($tailnet.State -eq 'Running' -and $tailnet.IPv4) { $tailnet.IPv4 } else { $null }
        }
    }
}

function Show-StreamDisplaySettings($Owner) {
    $dialog = [Windows.Forms.Form]::new()
    $dialog.Text = 'MatchDesk 串流显示设置'
    $dialog.StartPosition = 'CenterParent'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.ClientSize = [Drawing.Size]::new(520, 232)
    $dialog.AutoScaleDimensions = [Drawing.SizeF]::new(96, 96)
    $dialog.AutoScaleMode = 'Dpi'
    $dialog.MinimizeBox = $false
    $dialog.MaximizeBox = $false
    $dialog.ShowInTaskbar = $false

    $label = [Windows.Forms.Label]::new()
    $label.Text = '从 Sunshine 显示设备列表复制已确认的虚拟显示器 ID。'
    $label.SetBounds(16, 14, 488, 24)
    $id = [Windows.Forms.TextBox]::new()
    $id.AccessibleName = '虚拟显示器 ID'
    $id.SetBounds(16, 42, 488, 26)
    $modes = [Windows.Forms.ComboBox]::new()
    $modes.AccessibleName = '串流显示模式'
    $modes.DropDownStyle = 'DropDownList'
    $modes.SetBounds(16, 80, 488, 26)
    [void]$modes.Items.Add('实验性防窥 · 请求只启用虚拟显示器')
    [void]$modes.Items.Add('扩展屏 · 保留实体显示器')
    $modes.SelectedIndex = 1

    $note = [Windows.Forms.Label]::new()
    $note.Text = '先结束串流。应用或撤销设置会重启托管的 Sunshine。' + [Environment]::NewLine +
        '显示切换失败时，串流可能继续。防窥需现场验收。'
    $note.SetBounds(16, 118, 488, 51)
    $apply = [Windows.Forms.Button]::new()
    $apply.Text = '应用并重启 Sunshine'
    $apply.SetBounds(330, 184, 174, 29)
    $apply.Add_Click({
        $parsed = [Guid]::Empty
        if (-not [Guid]::TryParse($id.Text, [ref]$parsed) -or $parsed -eq [Guid]::Empty) {
            [void][Windows.Forms.MessageBox]::Show($dialog, '请输入完整的虚拟显示器 ID。', $dialog.Text)
            return
        }
        $dialog.DialogResult = 'OK'
    })
    $disable = [Windows.Forms.Button]::new()
    $disable.Text = '撤销 MatchDesk 设置'
    $disable.SetBounds(16, 184, 176, 29)
    $disable.DialogResult = 'Retry'
    $dialog.Controls.AddRange(@($label, $id, $modes, $note, $apply, $disable))
    $dialog.AcceptButton = $apply

    try {
        $result = $dialog.ShowDialog($Owner)
        if ($result -notin 'OK', 'Retry') { return }
        $scriptPath = Join-Path $PSScriptRoot 'Set-StreamPrivacy.ps1'
        $arguments = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'RemoteSigned',
            '-File', ('"{0}"' -f $scriptPath), '-RestartSunshine')
        if ($result -eq 'OK') {
            $mode = if ($modes.SelectedIndex -eq 1) { 'Extend' } else { 'Privacy' }
            $arguments += @('-VirtualDisplayId', ([Guid]$id.Text).ToString('D'), '-Mode', $mode)
        } else {
            $arguments += '-Disable'
        }
        $start = @{
            FilePath = Join-Path $PSHOME 'powershell.exe'
            ArgumentList = $arguments
            Verb = 'RunAs'
            Wait = $true
            PassThru = $true
            WindowStyle = 'Hidden'
        }
        $process = Start-Process @start
        if ($process.ExitCode -ne 0) { throw 'Sunshine display configuration failed.' }
        [void][Windows.Forms.MessageBox]::Show($Owner, '设置已应用，请实际检查现场屏幕与客户端画面。', 'MatchDesk Host')
    } catch {
        [void][Windows.Forms.MessageBox]::Show($Owner, '未完成设置。请确认管理员授权、MatchDesk 托管的 Sunshine 及显示配置。', 'MatchDesk Host')
    } finally {
        $dialog.Dispose()
    }
}

function Show-WindowsHost {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = [Windows.Forms.Form]::new()
    $form.Text = 'MatchDesk Host'
    $form.StartPosition = 'CenterScreen'
    $form.ClientSize = [Drawing.Size]::new(588, 520)
    $form.FormBorderStyle = 'FixedDialog'
    $form.AutoScaleDimensions = [Drawing.SizeF]::new(96, 96)
    $form.AutoScaleMode = 'Dpi'
    $form.MaximizeBox = $false
    $form.BackColor = [Drawing.Color]::FromArgb(246, 249, 253)
    $form.ForeColor = [Drawing.Color]::FromArgb(16, 28, 44)
    $icon = Join-Path $PSScriptRoot 'MatchDesk.ico'
    if (Test-Path -LiteralPath $icon -PathType Leaf) {
        $form.Icon = [Drawing.Icon]::new($icon)
    }

    function Add-StatusLabel([string]$Text, [int]$Y, [int]$Width = 540, [int]$Height = 24) {
        $label = [Windows.Forms.Label]::new()
        $label.Text = $Text
        $label.SetBounds(24, $Y, $Width, $Height)
        $form.Controls.Add($label)
        return $label
    }

    function Add-ActionButton([string]$Text, [int]$Y) {
        $button = [Windows.Forms.Button]::new()
        $button.Text = $Text
        $button.SetBounds(388, $Y, 176, 29)
        $form.Controls.Add($button)
        return $button
    }

    $title = Add-StatusLabel 'MatchDesk' 16 345 34
    $title.Font = [Drawing.Font]::new($form.Font.FontFamily, 20, [Drawing.FontStyle]::Bold)
    [void](Add-StatusLabel '管理这台电脑的远程控制和游戏串流。' 53)

    $rustDeskLabel = Add-StatusLabel 'RustDesk' 91 350
    $rustDeskButton = Add-ActionButton '打开远程控制设置' 85
    [void](Add-StatusLabel '无人值守远控需要启用 RustDesk 服务，并在安全设置中设置永久密码。' 117)

    $tailnetLabel = Add-StatusLabel '内置 Tailnet' 157 350
    $tailnetLoginButton = Add-ActionButton '登录 Tailnet…' 151
    [void](Add-StatusLabel '首次使用时，请在浏览器授权这台主机，完成后刷新状态。' 184)
    $tailnetServiceLabel = Add-StatusLabel 'Tailnet 后台服务' 218 535
    [void](Add-StatusLabel '游戏串流主机地址' 257 130)
    $ip = [Windows.Forms.TextBox]::new()
    $ip.ReadOnly = $true
    $ip.AccessibleName = 'Moonlight 主机的 Tailnet IPv4'
    $ip.SetBounds(158, 253, 180, 25)
    $form.Controls.Add($ip)

    $sunshineLabel = Add-StatusLabel 'Sunshine' 307 350
    $sunshineButton = Add-ActionButton '配置 Sunshine / 输入 PIN' 301
    $sunshineEndpoint = Add-StatusLabel '本机串流接口' 335
    [void](Add-StatusLabel '首次串流时，在 Sunshine 本机管理页输入客户端显示的配对 PIN。' 362)
    [void](Add-StatusLabel '请在另一台设备实测锁屏、注销和重启后能否出画面。' 388)
    $refreshButton = Add-ActionButton '刷新状态' 429
    $displaySettings = Add-ActionButton '串流显示设置' 429
    $displaySettings.Left = 205
    $displaySettings.Enabled = Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Set-StreamPrivacy.ps1') -PathType Leaf
    $privacyScreensaver = Add-ActionButton '本机防窥屏保' 429
    $privacyScreensaver.Left = 24
    $screensaverPath = Join-Path $PSScriptRoot 'Show-PrivacyScreensaver.ps1'
    $privacyScreensaver.Enabled = Test-Path -LiteralPath $screensaverPath -PathType Leaf
    [void](Add-StatusLabel '防窥屏保图片' 476 176)
    $chooseScreensaverImage = Add-ActionButton '选择本机图片…' 470
    $chooseScreensaverImage.Left = 205
    $chooseScreensaverImage.Enabled = $privacyScreensaver.Enabled
    $resetScreensaverImage = Add-ActionButton '恢复纯黑屏保' 470
    $resetScreensaverImage.Enabled = $privacyScreensaver.Enabled

    $tailnetLabels = @{
        Running = '已连接'
        Starting = '正在连接'
        Stopped = '已断开'
        NeedsLogin = '需要登录'
        NeedsMachineAuth = '等待管理员批准此设备'
        Unavailable = '无法读取连接状态'
    }
    function Get-ServiceLabel($Service) {
        switch ([string]$Service.Status) {
            Running {
                if ($Service.StartType -eq 'Automatic') { '后台服务正在运行（开机启动）' }
                else { '后台服务正在运行（未设为开机启动）' }
            }
            StartPending { '后台服务正在启动' }
            StopPending { '后台服务正在停止' }
            default { '后台服务未运行' }
        }
    }

    $refresh = {
        $rustDeskPath = Get-InstalledExecutable 'RustDesk' 'RustDesk.exe' 'RustDesk'
        $rustDeskService = Get-Service -Name 'RustDesk' -ErrorAction SilentlyContinue
        $tailnetService = Get-Service -Name 'MatchDeskTailnet' -ErrorAction SilentlyContinue
        $sunshineServices = @(Get-Service -Name 'SunshineService', 'SunshineSvc' -ErrorAction SilentlyContinue)
        $sunshineService = $sunshineServices | Where-Object Status -eq 'Running' | Select-Object -First 1
        if (-not $sunshineService) { $sunshineService = $sunshineServices | Select-Object -First 1 }

        $rustDeskLabel.Text = 'RustDesk  ·  ' + $(if ($rustDeskService) {
            Get-ServiceLabel $rustDeskService
        } elseif ($rustDeskPath) { '已安装，未注册后台服务' } else { '未检测到安装' })
        $rustDeskButton.Enabled = [bool]$rustDeskPath

        $tailnetState = Get-MatchDeskTailnetStatus
        $tailnetLabel.Text = '内置 Tailnet  ·  ' + $tailnetLabels[$tailnetState.State]
        $tailnetServiceLabel.Text = 'Tailnet  ·  ' + $(if ($tailnetService) {
            Get-ServiceLabel $tailnetService
        } else { '未检测到后台服务' })
        $ip.Text = $tailnetState.IPv4
        $tailnetLoginButton.Enabled = $tailnetService.Status -eq 'Running' -and
            $tailnetState.State -in 'NeedsLogin', 'Stopped'

        $sunshineLabel.Text = 'Sunshine  ·  ' + $(if ($sunshineService) {
            Get-ServiceLabel $sunshineService
        } elseif (Get-Process -Name 'sunshine' -ErrorAction SilentlyContinue) {
            '应用正在运行'
        } else { '未检测到后台服务' })
        $sunshineEndpoint.Text = if (Test-SunshineGameStreamEndpoint) {
            '本机串流接口有响应，画面、音频和输入待客户端验证。'
        } else {
            '默认本机串流接口暂无响应，可在 Sunshine 检查端口和显示器。'
        }
    }

    $rustDeskButton.Add_Click({
        try {
            $path = Get-InstalledExecutable 'RustDesk' 'RustDesk.exe' 'RustDesk'
            if ($path) { Start-Process -FilePath $path -WorkingDirectory (Split-Path -LiteralPath $path) -ErrorAction Stop }
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, '无法打开 RustDesk。', $form.Text)
        }
    })
    $tailnetLoginButton.Add_Click({
        try {
            $launcher = Join-Path $PSScriptRoot 'Open-Host.ps1'
            $arguments = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'RemoteSigned',
                '-WindowStyle', 'Hidden', '-File', ('"{0}"' -f $launcher), '-TailnetLogin')
            Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -Verb RunAs -ErrorAction Stop
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, '登录 Tailnet 需要本机管理员授权。', $form.Text)
        }
    })
    $sunshineButton.Add_Click({
        try {
            Start-Process 'https://localhost:47990' -ErrorAction Stop
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, '无法打开 Sunshine 的本机网页。', $form.Text)
        }
    })
    $refreshButton.Add_Click($refresh)
    $displaySettings.Add_Click({ Show-StreamDisplaySettings $form; & $refresh })
    $privacyScreensaver.Add_Click({
        $confirm = [Windows.Forms.MessageBox]::Show(
            $form,
            '遮挡本机桌面。请先确认当前串流仍有画面。按本机 Esc 退出，也会在 30 分钟后自动退出。现在开启？',
            $privacyScreensaver.Text,
            [Windows.Forms.MessageBoxButtons]::YesNo,
            [Windows.Forms.MessageBoxIcon]::Question,
            [Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($confirm -ne [Windows.Forms.DialogResult]::Yes) { return }
        try {
            $arguments = @('-NoProfile', '-NonInteractive', '-STA', '-ExecutionPolicy', 'RemoteSigned',
                '-File', ('"{0}"' -f $screensaverPath), '-ShowErrors')
            Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -WindowStyle Hidden
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, '无法启动本机防窥屏保。', $privacyScreensaver.Text)
        }
    })
    $chooseScreensaverImage.Add_Click({
        $picker = [Windows.Forms.OpenFileDialog]::new()
        $picker.Title = $chooseScreensaverImage.Text
        $picker.Filter = 'PNG / JPEG (*.png;*.jpg;*.jpeg)|*.png;*.jpg;*.jpeg'
        $picker.CheckFileExists = $true
        $picker.DereferenceLinks = $false
        $picker.RestoreDirectory = $true
        try {
            if ($picker.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
            & $screensaverPath -Check
            [MatchDeskPrivacyScreensaver]::SaveImage([MatchDeskPrivacyScreensaver]::ImagePath, $picker.FileName)
            [void][Windows.Forms.MessageBox]::Show($form, '已保存图片，下次开启防窥屏保时生效。', $form.Text)
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, '无法保存图片。请选择本地磁盘上的 PNG 或 JPEG，文件不超过 32 MiB，最长边不超过 8192 像素，总像素不超过 3200 万。', $form.Text)
        } finally { $picker.Dispose() }
    })
    $resetScreensaverImage.Add_Click({
        try {
            & $screensaverPath -Check
            [MatchDeskPrivacyScreensaver]::ResetImage([MatchDeskPrivacyScreensaver]::ImagePath)
            [void][Windows.Forms.MessageBox]::Show($form, '已恢复纯黑屏保，下次开启时生效。', $form.Text)
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, '无法恢复纯黑屏保。', $form.Text)
        }
    })
    $form.Add_Shown($refresh)
    try {
        [void]$form.ShowDialog()
    } finally {
        $form.Dispose()
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($Diagnostics) {
        Get-MatchDeskHostDiagnostics | ConvertTo-Json -Depth 4 -Compress
    } elseif ($TailnetLogin) {
        Open-MatchDeskTailnetLogin
    } else {
        Show-WindowsHost
    }
}
