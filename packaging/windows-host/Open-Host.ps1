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

function ConvertFrom-TailscaleStatus([string]$Json) {
    $result = [pscustomobject]@{ State = 'Unavailable'; IPv4 = '' }
    try {
        $status = ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    } catch {
        return $result
    }

    switch ($status.BackendState) {
        { $_ -in 'NeedsLogin', 'NeedsMachineAuth', 'Starting', 'Stopped', 'Running' } { $result.State = $_ }
    }
    if ($result.State -eq 'Running') {
        foreach ($address in $status.TailscaleIPs) {
            $ipv4 = $null
            if ([Net.IPAddress]::TryParse([string]$address, [ref]$ipv4) -and
                $ipv4.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork) {
                $result.IPv4 = $ipv4.ToString()
                break
            }
        }
    }
    return $result
}

function Get-TailscaleStatus([string]$Executable) {
    if (-not $Executable) { return ConvertFrom-TailscaleStatus '' }

    $process = [Diagnostics.Process]::new()
    $process.StartInfo.FileName = $Executable
    $process.StartInfo.WorkingDirectory = Split-Path -LiteralPath $Executable
    $process.StartInfo.Arguments = 'status --json --peers=false'
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true
    try {
        [void]$process.Start()
        $output = $process.StandardOutput.ReadToEndAsync()
        [void]$process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(2000)) {
            $process.Kill()
            return ConvertFrom-TailscaleStatus ''
        }
        if ($process.ExitCode -eq 0) {
            return ConvertFrom-TailscaleStatus ($output.GetAwaiter().GetResult())
        }
        return ConvertFrom-TailscaleStatus ''
    } catch {
        return ConvertFrom-TailscaleStatus ''
    } finally {
        $process.Dispose()
    }
}

function Show-WindowsHost {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = [Windows.Forms.Form]::new()
    $form.Text = 'RustDesk 串流主机'
    $form.StartPosition = 'CenterScreen'
    $form.ClientSize = [Drawing.Size]::new(588, 326)
    $form.FormBorderStyle = 'FixedDialog'
    $form.AutoScaleMode = 'Dpi'
    $form.MaximizeBox = $false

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

    $rustDeskLabel = Add-StatusLabel 'RustDesk' 30 350
    $rustDeskButton = Add-ActionButton '打开 RustDesk' 24

    $tailscaleLabel = Add-StatusLabel 'Tailscale' 82 350
    $tailscaleButton = Add-ActionButton '打开 Tailscale 托盘' 76
    [void](Add-StatusLabel '首次使用时，右键单击 Windows 通知区域里的 Tailscale 图标，选择 Log in。' 108)
    [void](Add-StatusLabel '登录或从托盘重新连接后，点「刷新状态」。' 132)
    [void](Add-StatusLabel 'Moonlight 主机地址' 164 130)
    $ip = [Windows.Forms.TextBox]::new()
    $ip.ReadOnly = $true
    $ip.AccessibleName = 'Moonlight 主机的 Tailnet IPv4'
    $ip.SetBounds(158, 160, 180, 25)
    $form.Controls.Add($ip)

    $sunshineLabel = Add-StatusLabel 'Sunshine' 216 350
    $sunshineButton = Add-ActionButton '配置 Sunshine / 输入 PIN' 210
    [void](Add-StatusLabel '在本机浏览器创建或使用 Sunshine 账户，并在 PIN 页面完成 Moonlight 配对。' 242)
    $refreshButton = Add-ActionButton '刷新状态' 275

    $tailscaleLabels = @{
        Running = '已连接'
        Starting = '正在连接'
        Stopped = '已断开，可从托盘重新连接'
        NeedsLogin = '需要登录'
        NeedsMachineAuth = '等待管理员批准此设备'
        Unavailable = '无法读取连接状态'
    }
    function Get-ServiceLabel($Service) {
        switch ([string]$Service.Status) {
            Running { '后台服务正在运行' }
            StartPending { '后台服务正在启动' }
            StopPending { '后台服务正在停止' }
            default { '后台服务未运行' }
        }
    }

    $refresh = {
        $rustDeskPath = Get-InstalledExecutable 'RustDesk' 'RustDesk.exe' 'RustDesk'
        $tailscalePath = Get-InstalledExecutable 'Tailscale' 'tailscale.exe' 'Tailscale'
        $trayPath = Get-InstalledExecutable 'Tailscale' 'tailscale-ipn.exe' 'Tailscale'
        $rustDeskService = Get-Service -Name 'RustDesk' -ErrorAction SilentlyContinue
        $tailscaleService = Get-Service -Name 'Tailscale' -ErrorAction SilentlyContinue
        $sunshineServices = @(Get-Service -Name 'SunshineService', 'SunshineSvc' -ErrorAction SilentlyContinue)
        $sunshineService = $sunshineServices | Where-Object Status -eq 'Running' | Select-Object -First 1
        if (-not $sunshineService) { $sunshineService = $sunshineServices | Select-Object -First 1 }

        $rustDeskLabel.Text = 'RustDesk  ·  ' + $(if ($rustDeskService) {
            Get-ServiceLabel $rustDeskService
        } elseif ($rustDeskPath) { '已安装，未注册后台服务' } else { '未检测到安装' })
        $rustDeskButton.Enabled = [bool]$rustDeskPath

        $tailscaleState = Get-TailscaleStatus $tailscalePath
        $tailscaleLabel.Text = 'Tailscale  ·  ' + $(if ($tailscaleState.State -eq 'Unavailable' -and
            $tailscaleService -and $tailscaleService.Status -ne 'Running') {
            Get-ServiceLabel $tailscaleService
        } elseif ($tailscalePath -or $trayPath -or $tailscaleService) {
            $tailscaleLabels[$tailscaleState.State]
        } else { '未检测到安装' })
        $ip.Text = $tailscaleState.IPv4
        $tailscaleButton.Enabled = [bool]$trayPath

        $sunshineLabel.Text = 'Sunshine  ·  ' + $(if ($sunshineService) {
            Get-ServiceLabel $sunshineService
        } elseif (Get-Process -Name 'sunshine' -ErrorAction SilentlyContinue) {
            '应用正在运行'
        } else { '未检测到后台服务' })
    }

    $rustDeskButton.Add_Click({
        try {
            $path = Get-InstalledExecutable 'RustDesk' 'RustDesk.exe' 'RustDesk'
            if ($path) { Start-Process -FilePath $path -WorkingDirectory (Split-Path -LiteralPath $path) -ErrorAction Stop }
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, '无法打开 RustDesk。', $form.Text)
        }
    })
    $tailscaleButton.Add_Click({
        try {
            $path = Get-InstalledExecutable 'Tailscale' 'tailscale-ipn.exe' 'Tailscale'
            if ($path) { Start-Process -FilePath $path -WorkingDirectory (Split-Path -LiteralPath $path) -ErrorAction Stop }
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, '无法打开 Tailscale 托盘。', $form.Text)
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
    $form.Add_Shown($refresh)
    try {
        [void]$form.ShowDialog()
    } finally {
        $form.Dispose()
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    Show-WindowsHost
}
