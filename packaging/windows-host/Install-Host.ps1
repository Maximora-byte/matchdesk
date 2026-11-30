[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PayloadDirectory,
    [Parameter(Mandatory)][string]$InstallRoot,
    [switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'

function Get-ComponentManifest {
    $manifestPath = Join-Path $PSScriptRoot 'payloads.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $files = @{RustDesk='rustdesk.msi'; Tailscale='tailscale.msi'; Sunshine='sunshine.zip'}
    $hosts = @{RustDesk='github.com'; Tailscale='pkgs.tailscale.com'; Sunshine='github.com'}
    $entries = @{}
    foreach ($entry in $manifest.components) {
        if (-not $files.ContainsKey($entry.id) -or $files[$entry.id] -cne $entry.filename -or
            $entries.ContainsKey($entry.id) -or $entry.sha256 -notmatch '^[0-9a-f]{64}$') {
            throw "Invalid component in the Windows host payload manifest."
        }
        $uri = [uri]$entry.url
        if ($uri.Scheme -ne 'https' -or $uri.Host -ne $hosts[$entry.id] -or -not $uri.IsDefaultPort -or
            $uri.UserInfo -or $uri.Query -or $uri.Fragment) {
            throw "The $($entry.id) download is not from its official HTTPS endpoint."
        }
        $entries[$entry.id] = $entry
    }
    if ($entries.Count -ne $files.Count) { throw 'The Windows host installer is incomplete.' }
    return $entries
}

function Assert-VerifiedPayload {
    param($Entry, [string]$Path)
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash -ine $Entry.sha256) {
        throw "The $($Entry.id) installer checksum did not match."
    }
    if ($Entry.publisher) {
        $signature = Get-AuthenticodeSignature -LiteralPath $Path
        if ($signature.Status -ne 'Valid' -or
            -not ($signature.SignerCertificate.Subject -like "*$($Entry.publisher)*")) {
            throw "The $($Entry.id) installer publisher did not verify."
        }
    }
}

function Get-VerifiedPayload {
    param($Entry, [switch]$AllowDownload)
    $path = Join-Path $PayloadDirectory $Entry.filename
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        if (-not $AllowDownload) { throw "Missing $($Entry.filename)." }
        $temp = Join-Path $PayloadDirectory ("partial-" + $Entry.filename)
        Write-Host "Downloading $($Entry.id) from its official release."
        try {
            Invoke-WebRequest -UseBasicParsing -Uri $Entry.url -OutFile $temp -TimeoutSec 120 -MaximumRedirection 5
            Assert-VerifiedPayload -Entry $Entry -Path $temp
            Move-Item -LiteralPath $temp -Destination $path
        } finally {
            if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
        }
    }
    Assert-VerifiedPayload -Entry $Entry -Path $path
    return (Get-Item -LiteralPath $path).FullName
}

function Get-InstalledExecutable {
    param([string]$ServiceName, [string]$ProductDirectory, [string]$Executable)

    $service = Get-CimInstance Win32_Service -Filter "Name='$ServiceName'" |
        Select-Object -First 1
    if ($service -and $service.PathName -match '^(?:"([^"]+[.]exe)"|(.+?[.]exe))(?:\s|$)') {
        $serviceExecutable = if ($Matches[1]) { $Matches[1] } else { $Matches[2] }
        $sibling = Join-Path (Split-Path -Parent $serviceExecutable) $Executable
        if (Test-Path -LiteralPath $sibling -PathType Leaf) {
            return (Get-Item -LiteralPath $sibling).FullName
        }
    }

    $standard = Join-Path (Join-Path $env:ProgramFiles $ProductDirectory) $Executable
    if (Test-Path -LiteralPath $standard -PathType Leaf) {
        return (Get-Item -LiteralPath $standard).FullName
    }
    if ($service) {
        throw "$ServiceName is already registered, but its executable cannot be located. Repair the existing installation first."
    }
}

function Invoke-ComponentInstaller {
    param([string]$Name, [string]$Package, [string[]]$Properties)

    $log = Join-Path $script:LogDirectory "$Name.msi.log"
    $arguments = @('/i', ('"{0}"' -f $Package), '/qn', '/norestart', '/L*v', ('"{0}"' -f $log)) + $Properties
    $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32/msiexec.exe') `
        -ArgumentList $arguments -WindowStyle Hidden -Wait -PassThru
    switch ($process.ExitCode) {
        0 { }
        3010 { $script:RestartNeeded = $true }
        default { throw "$Name installation returned $($process.ExitCode). See $log." }
    }
}

function Configure-TailscaleStartup {
    param([string]$Executable, [bool]$FreshInstall)

    $service = Get-Service -Name 'Tailscale' -ErrorAction SilentlyContinue
    if (-not $service) {
        if ($script:RestartNeeded) { return }
        throw 'The Tailscale service is missing.'
    }
    if ($service.StartType -ne 'Automatic') {
        Set-Service -Name $service.Name -StartupType Automatic
    }
    if ($service.Status -ne 'Running') {
        Start-Service -Name $service.Name
        $service.WaitForStatus('Running', [TimeSpan]::FromSeconds(15))
    }

    $arguments = @('set', '--unattended=true')
    if ($FreshInstall) { $arguments += @('--accept-dns=false', '--accept-routes=false', '--exit-node=') }
    $lastCode = 1
    for ($try = 0; $try -lt 3; $try++) {
        & $Executable @arguments 2>&1 | Out-Null
        $lastCode = $LASTEXITCODE
        if ($lastCode -eq 0) { break }
        Start-Sleep -Milliseconds 500
    }
    if ($lastCode -ne 0 -and -not $script:RestartNeeded) {
        throw "Tailscale did not accept its background startup settings (exit code $lastCode). The existing node identity was preserved."
    }
}

try {
    $manifest = Get-ComponentManifest
    if ($ValidateOnly) {
        foreach ($entry in $manifest.Values) { Get-VerifiedPayload -Entry $entry | Out-Null }
        Write-Output 'RustDesk, Tailscale and Sunshine payloads verified.'
        exit 0
    }

    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') {
        throw 'This package requires native 64-bit x86 Windows.'
    }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator access is required to install Windows host services.'
    }

    $expectedRoot = Join-Path $env:ProgramFiles 'RustDesk Windows Host'
    if ([IO.Path]::GetFullPath($InstallRoot).TrimEnd('\') -ine $expectedRoot.TrimEnd('\')) {
        throw "The Windows host install directory must be $expectedRoot."
    }
    if ((Test-Path -LiteralPath $expectedRoot) -and
        ((Get-Item -LiteralPath $expectedRoot -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The Windows host install directory must not be a link.'
    }
    $script:LogDirectory = Join-Path $expectedRoot 'logs'
    New-Item -ItemType Directory -Force -Path $script:LogDirectory | Out-Null
    $script:RestartNeeded = $false

    $rustdesk = Get-InstalledExecutable -ServiceName RustDesk -ProductDirectory RustDesk -Executable RustDesk.exe
    $tailscale = Get-InstalledExecutable -ServiceName Tailscale -ProductDirectory Tailscale -Executable tailscale.exe
    $sunshineRoot = Join-Path $expectedRoot 'Sunshine'
    $sunshineSetup = Join-Path $PSScriptRoot 'Install-Sunshine.ps1'
    $global:LASTEXITCODE = 0
    $sunshinePlan = & $sunshineSetup -Probe -InstallRoot $sunshineRoot
    if ($LASTEXITCODE -ne 0 -or $sunshinePlan -notin 'Preserved', 'Ready', 'NeedsArchive') {
        throw 'The Sunshine upgrade plan could not be determined.'
    }
    $sunshinePayload = Join-Path $PayloadDirectory $manifest.Sunshine.filename
    if ($sunshinePlan -eq 'NeedsArchive') { $sunshinePayload = Get-VerifiedPayload -Entry $manifest.Sunshine -AllowDownload }
    if (-not $rustdesk) { $rustdeskPayload = Get-VerifiedPayload -Entry $manifest.RustDesk -AllowDownload }
    if (-not $tailscale) { $tailscalePayload = Get-VerifiedPayload -Entry $manifest.Tailscale -AllowDownload }

    if ($rustdesk) {
        Write-Output 'Preserved the existing RustDesk installation and server configuration.'
    } else {
        Invoke-ComponentInstaller -Name RustDesk -Package $rustdeskPayload `
            -Properties @('CREATESTARTMENUSHORTCUTS=N', 'CREATEDESKTOPSHORTCUTS=N', 'INSTALLPRINTER=N')
        Write-Output 'Installed RustDesk. An existing server configuration can be imported in RustDesk.'
    }

    $freshTailscale = -not $tailscale
    if ($freshTailscale) {
        Invoke-ComponentInstaller -Name Tailscale -Package $tailscalePayload -Properties @('TS_NOLAUNCH=1')
        $tailscale = Get-InstalledExecutable -ServiceName Tailscale -ProductDirectory Tailscale -Executable tailscale.exe
    } else {
        Write-Output 'Reused the existing Tailscale installation and device identity.'
    }
    if ($tailscale) {
        Configure-TailscaleStartup -Executable $tailscale -FreshInstall $freshTailscale
    } elseif (-not $script:RestartNeeded) {
        throw 'The Tailscale executable was not installed.'
    }

    $global:LASTEXITCODE = 0
    & $sunshineSetup -ArchivePath $sunshinePayload -InstallRoot $sunshineRoot
    if ($LASTEXITCODE -ne 0) { throw "Sunshine setup exited with code $LASTEXITCODE." }
    if ($sunshinePlan -eq 'Preserved') {
        $existingSunshine = Get-Service -Name SunshineService,SunshineSvc -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($existingSunshine) {
            if ($existingSunshine.StartType -ne 'Automatic') {
                Set-Service -Name $existingSunshine.Name -StartupType Automatic
            }
            if ($existingSunshine.Status -ne 'Running') { Start-Service -Name $existingSunshine.Name }
        }
    }

    if ($script:RestartNeeded) { exit 3010 }
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
