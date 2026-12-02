#Requires -Version 5.1
#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RustDeskArtifactDirectory,
    [Parameter(Mandatory)][string]$SunshineArtifactDirectory,
    [Parameter(Mandatory)][string]$StagingScripts
)

$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
        $env:RUNNER_OS -cne 'Windows' -or -not [Environment]::Is64BitOperatingSystem) {
    throw 'The live trial smoke test runs only on a disposable GitHub-hosted x64 Windows runner.'
}

$sourceCommit = '10dd2843eb9c967191c85cd2ece7833bfd3a5fa3'
$expectedRustDeskSha = '6562cd0d268b35c9a1a0ecfc2aa136ad94901dddd26d643f516fce90331d72a6'
$expectedSunshineSha = '9789e1ae60de44ae84590a91cc27e5f5030eb064cf153dd6ce2ce389341e9a96'
$expectedArchiveSha = 'bf8206ac1a1aea167156b2b0adc97f267ac82df6c3e5554d5d52c628343cfe5b'
$expectedProbeSha = '89392127db6c5d0ca1bc9e699bd812eadaf50628c028e0431c7a0a37fa62ca83'
$pair = & (Join-Path $StagingScripts 'Test-DisplayRecoveryTrialArtifacts.ps1') `
    -RustDeskArtifactDirectory $RustDeskArtifactDirectory -SunshineArtifactDirectory $SunshineArtifactDirectory `
    -ExpectedSourceCommit $sourceCommit | ConvertFrom-Json
if ($pair.serviceName -cne 'RustDesk' -or $pair.rustDeskSha256 -ine $expectedRustDeskSha -or
        $pair.sunshineSha256 -ine $expectedSunshineSha -or $pair.sunshineArchiveSha256 -ine $expectedArchiveSha) {
    throw 'The candidate artifacts do not match the immutable verified pair.'
}
$sunshineManifest = Get-Content -LiteralPath (Join-Path $SunshineArtifactDirectory 'sunshine-candidate.json') -Raw | ConvertFrom-Json
if ($sunshineManifest.sourceCommit -cne $sourceCommit -or
        $sunshineManifest.probeFile -cne 'matchdesk-display-probe.exe' -or
        $sunshineManifest.probeSha256 -cne $expectedProbeSha) {
    throw 'The Sunshine manifest does not identify the same-source paired admission probe.'
}
$probe = Join-Path $SunshineArtifactDirectory $sunshineManifest.probeFile
if ((Get-FileHash -LiteralPath $probe -Algorithm SHA256).Hash -ine $expectedProbeSha) {
    throw 'The probe does not match the immutable same-source diagnostic binary.'
}

$probeService = 'MatchDeskDisplayTrialConsole'
$existingNames = @('RustDesk', 'MatchDesk', 'SunshineService', 'SunshineSvc', $probeService)
$scope = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'MatchDeskDisplayRecovery'
if ((Get-Service -Name $existingNames -ErrorAction SilentlyContinue) -or
        (Get-Process -Name MatchDesk,RustDesk,Sunshine -ErrorAction SilentlyContinue) -or
        (Test-Path -LiteralPath $scope)) {
    throw 'The live trial requires a clean hosted Windows runner.'
}

$work = Join-Path $env:RUNNER_TEMP ('matchdesk-display-trial-' + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $work
Copy-Item -LiteralPath $probe -Destination $work
$launcher = Join-Path $work 'console-runner.exe'
$compiler = Join-Path $env:SystemRoot 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $compiler /nologo /warnaserror+ /target:exe /platform:x64 /reference:System.ServiceProcess.dll `
    "/out:$launcher" (Join-Path $PSScriptRoot 'DisplayTrialConsoleService.cs')
if ($LASTEXITCODE -ne 0) { throw 'The native console test launcher did not compile.' }

function Invoke-ConsoleInspection([string]$Mode) {
    $request = Join-Path $work 'request.txt'
    $result = Join-Path $work 'result.txt'
    if (Test-Path -LiteralPath $result) { Remove-Item -LiteralPath $result }
    Set-Content -LiteralPath $request -Value $Mode -Encoding ascii
    Start-Service -Name $probeService
    try {
        $deadline = [DateTime]::UtcNow.AddSeconds(40)
        while (-not (Test-Path -LiteralPath $result) -and [DateTime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 250
        }
        if (-not (Test-Path -LiteralPath $result)) { throw "The console helper did not report the $Mode result." }
        $lines = @(Get-Content -LiteralPath $result)
        if ($lines.Count -lt 4) { throw 'Malformed console inspection result.' }
        [pscustomobject]@{
            Status = $lines[0]
            Session = $lines[1]
            Fingerprint = $lines[2]
            Detail = $lines[3..($lines.Count - 1)] -join "`n"
        }
    } finally {
        Stop-Service -Name $probeService -ErrorAction Stop
    }
}

function Write-TrialSummary([string]$Message) {
    Write-Host $Message
    if ($env:GITHUB_STEP_SUMMARY) { Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $Message }
}

$helperRegistered = $false
$trialRegistered = $false
$firewallNames = @()
try {
    $null = New-Service -Name $probeService -BinaryPathName ('"{0}" "{1}"' -f $launcher, $work) -StartupType Manual
    $helperRegistered = $true
    $before = Invoke-ConsoleInspection preflight
    if ($before.Status -eq 'unavailable') {
        Write-TrialSummary "### Paired admission unavailable on this runner`n`n$($before.Detail)`n`nThe RustDesk trial service was never registered or started."
        return
    }
    if ($before.Status -ne 'ready' -or $before.Fingerprint -notmatch '^[0-9A-F]{64}$') {
        throw "Console preflight failed: $($before.Detail)"
    }
    Write-TrialSummary "LocalSystem active console $($before.Session) has queryable CCD paths."

    $sunshineRoot = Join-Path $work 'sunshine'
    Expand-Archive -LiteralPath $pair.sunshineArchive -DestinationPath $sunshineRoot
    $sunshine = Join-Path $sunshineRoot $pair.sunshineEntry
    & (Join-Path $PSScriptRoot 'Initialize-DisplayRecoveryScope.ps1')
    $staged = & (Join-Path $StagingScripts 'Stage-DisplayRecoveryTrial.ps1') `
        -RustDeskPath $pair.rustDeskPath -RustDeskSha256 $pair.rustDeskSha256 `
        -SunshinePath $sunshine -SunshineSha256 $pair.sunshineSha256 -ServiceName $pair.serviceName |
        ConvertFrom-Json
    if ($staged.candidatePath -ine (Join-Path $scope 'MatchDesk.exe')) { throw 'Unexpected staged candidate path.' }

    $withoutService = Invoke-ConsoleInspection paired
    if ($withoutService.Status -ne 'not-proven' -or $withoutService.Session -ne $before.Session -or
            $withoutService.Fingerprint -cne $before.Fingerprint -or
            $withoutService.Detail -notmatch 'approved image, service, or live console capability did not match') {
        throw "The staged approval did not preserve a closed gate before service startup: $($withoutService.Detail)"
    }

    if (Get-NetFirewallProfile -PolicyStore ActiveStore | Where-Object { $_.Enabled -ne 'True' }) {
        throw 'The hosted sandbox must have Windows Firewall enabled on every profile.'
    }
    foreach ($direction in @('Inbound', 'Outbound')) {
        $name = 'MatchDeskDisplayTrial-' + $direction + '-' + [Guid]::NewGuid()
        $null = New-NetFirewallRule -Name $name -DisplayName $name -Program $staged.candidatePath `
            -Direction $direction -Action Block -Profile Any
        $firewallNames += $name
    }

    $null = New-Service -Name $staged.serviceName -BinaryPathName $staged.serviceImageCommand -StartupType Manual
    $trialRegistered = $true
    Start-Service -Name $staged.serviceName
    $capability = Join-Path $scope 'console.host'
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    while (-not (Test-Path -LiteralPath $capability -PathType Leaf) -and [DateTime]::UtcNow -lt $deadline) {
        Start-Sleep -Seconds 1
    }

    $paired = Invoke-ConsoleInspection paired
    if ($paired.Status -ne 'permitted' -or $paired.Session -ne $before.Session -or
            $paired.Fingerprint -cne $before.Fingerprint -or
            $paired.Detail -notmatch 'approved live service and console host were verified') {
        throw "The real probe did not verify paired admission on the unchanged console: $($paired.Detail)"
    }
    Stop-Service -Name $staged.serviceName
    $after = Invoke-ConsoleInspection snapshot
    if ($after.Status -ne 'ready' -or $after.Session -ne $before.Session -or $after.Fingerprint -cne $before.Fingerprint) {
        throw 'The active CCD paths and modes after stopping the trial did not match preflight.'
    }
    foreach ($name in @('console.owner', 'sunshine.state', 'rustdesk.state', 'rustdesk.private.state')) {
        if (Test-Path -LiteralPath (Join-Path $scope $name)) { throw "The admission-only trial unexpectedly created $name." }
    }

    Write-TrialSummary "### Real paired admission passed`n`n$($paired.Detail)`n`nSource: $sourceCommit. Active CCD paths and modes were unchanged. Sunshine and capture sessions were not started."
} finally {
    if ($trialRegistered) {
        Stop-Service -Name $pair.serviceName -ErrorAction SilentlyContinue
        & "$env:SystemRoot/System32/sc.exe" delete $pair.serviceName | Out-Host
    }
    if ($helperRegistered) {
        Stop-Service -Name $probeService -ErrorAction SilentlyContinue
        & "$env:SystemRoot/System32/sc.exe" delete $probeService | Out-Host
    }
    # Retain the sandbox network block if process exit cannot be verified.
    if ($firewallNames.Count -gt 0) {
        try {
            $remaining = Get-CimInstance -ClassName Win32_Process -Filter "Name = 'MatchDesk.exe'" -ErrorAction Stop
            if (-not $remaining) {
                foreach ($name in $firewallNames) {
                    Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
                }
            }
        } catch {
            Write-Warning 'The trial process state could not be verified. The sandbox network block remains in place.'
        }
    }
}
