#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Status', SupportsShouldProcess)]
param(
    [Parameter(Mandatory, ParameterSetName = 'Enable')][Guid]$VirtualDisplayId,
    [Parameter(ParameterSetName = 'Enable')][ValidateSet('Privacy', 'Extend')][string]$Mode = 'Privacy',
    [Parameter(Mandatory, ParameterSetName = 'Disable')][switch]$Disable,
    [Parameter(ParameterSetName = 'Status')][switch]$Status,
    [Parameter(ParameterSetName = 'Enable')]
    [Parameter(ParameterSetName = 'Disable')][switch]$RestartSunshine
)

$ErrorActionPreference = 'Stop'

function Get-StreamPrivacyConfig([string]$Configuration) {
    $begin = '# MatchDesk stream privacy begin'
    $end = '# MatchDesk stream privacy end'
    $blockPattern = '\A# MatchDesk stream privacy begin\r?\n' +
        'output_name = (?<id>\{[0-9a-fA-F-]{36}\})\r?\n' +
        'dd_configuration_option = (?<preparation>ensure_only_display|ensure_active)\r?\n' +
        'dd_config_revert_on_disconnect = enabled\r?\n' +
        '# MatchDesk stream privacy end\r?\n'
    $block = [regex]::Match($Configuration, $blockPattern)
    $original = if ($block.Success) { $Configuration.Substring($block.Length) } else { $Configuration }
    if ($original.Contains($begin) -or $original.Contains($end)) {
        throw 'The MatchDesk privacy block has been edited. Restore it or remove it in Sunshine before proceeding.'
    }
    $displayId = $null
    $mode = $null
    if ($block.Success) {
        $displayId = [Guid]::Empty
        if (-not [Guid]::TryParseExact($block.Groups['id'].Value, 'B', [ref]$displayId) -or
            $displayId -eq [Guid]::Empty) {
            throw 'The managed privacy block does not contain a valid display ID.'
        }
        $mode = if ($block.Groups['preparation'].Value -eq 'ensure_active') { 'Extend' } else { 'Privacy' }
    }
    [PSCustomObject]@{
        Original = [string]$original
        ManagedDisplay = $displayId
        Mode = $mode
        HasExternalSettings = $original -match '(?im)^\s*(output_name|dd_configuration_option|dd_config_revert_on_disconnect)\s*='
    }
}

function New-StreamPrivacyConfig(
    [string]$Configuration,
    [Guid]$DisplayId,
    [ValidateSet('Privacy', 'Extend')][string]$Mode = 'Privacy'
) {
    if ($DisplayId -eq [Guid]::Empty) { throw 'Select a specific virtual display ID.' }
    $current = Get-StreamPrivacyConfig $Configuration
    if ($current.HasExternalSettings) {
        throw 'Sunshine already has display settings outside MatchDesk. Review and clear those three settings before enabling.'
    }
    $newline = if ($Configuration.Contains("`r`n")) { "`r`n" } else { "`n" }
    $preparation = if ($Mode -eq 'Extend') { 'ensure_active' } else { 'ensure_only_display' }
    $block = @(
        '# MatchDesk stream privacy begin'
        ('output_name = ' + $DisplayId.ToString('B'))
        ('dd_configuration_option = ' + $preparation)
        'dd_config_revert_on_disconnect = enabled'
        '# MatchDesk stream privacy end'
    )
    return ($block -join $newline) + $newline + $current.Original
}

function Get-ManagedSunshineConfig {
    $root = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'RustDesk Windows Host'
    $sunshine = Join-Path $root 'Sunshine'
    $config = Join-Path $sunshine 'config'
    $target = Join-Path $config 'sunshine.conf'
    $marker = Join-Path $sunshine '.matchall-sunshine-sha256'
    $serviceExe = Join-Path $sunshine 'tools\sunshinesvc.exe'
    $serviceKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\SunshineService'
    $serviceImage = Get-ItemPropertyValue -LiteralPath $serviceKey -Name ImagePath -ErrorAction SilentlyContinue
    if ($serviceImage -ine ('"{0}"' -f $serviceExe)) {
        throw 'Privacy setup requires the Sunshine service managed by the MatchDesk Windows installer.'
    }
    foreach ($path in @($root, $sunshine, $config, $target, $marker)) {
        $item = Get-Item -LiteralPath $path -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw 'MatchDesk requires a local Sunshine configuration without filesystem links.'
        }
    }
    if (-not (Test-Path -LiteralPath $marker -PathType Leaf) -or
        -not (Test-Path -LiteralPath $target -PathType Leaf)) {
        throw 'The managed Sunshine configuration is incomplete.'
    }
    return $target
}

function Set-StreamPrivacyFile([string]$Path, [byte[]]$Original, [string]$Updated, [Text.Encoding]$Encoding) {
    $temporary = Join-Path (Split-Path -Parent $Path) ('.matchdesk-privacy-' + [Guid]::NewGuid())
    try {
        [IO.File]::WriteAllText($temporary, $Updated, $Encoding)
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($Path)) -cne [Convert]::ToBase64String($Original)) {
            throw 'Sunshine configuration changed. Repeat after closing its configuration page.'
        }
        [IO.File]::Replace($temporary, $Path, [NullString]::Value)
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary }
    }
}

function Invoke-StreamDisplayProfileChange(
    [string]$Path,
    [byte[]]$OriginalBytes,
    [string]$Original,
    [string]$Updated,
    [Text.Encoding]$Encoding,
    [scriptblock]$Restart
) {
    $changed = $Original -cne $Updated
    if ($changed) { Set-StreamPrivacyFile $Path $OriginalBytes $Updated $Encoding }
    if (-not $Restart) { return }

    try {
        & $Restart
    } catch {
        if (-not $changed) { throw }
        $restartError = $_
        $savedBytes = [byte[]]($Encoding.GetPreamble() + $Encoding.GetBytes($Updated))
        try {
            Set-StreamPrivacyFile $Path $savedBytes $Original $Encoding
        } catch {
            throw "Sunshine restart failed ($restartError). Could not restore the previous configuration ($_)"
        }
        try {
            & $Restart
        } catch {
            throw "Sunshine restart failed ($restartError). MatchDesk restored the previous configuration but Sunshine could not restart ($_)."
        }
        throw "Sunshine restart failed ($restartError). MatchDesk restored the previous configuration and restarted Sunshine."
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $principal = [Security.Principal.WindowsPrincipal]::new($identity)
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            throw 'Open Windows PowerShell as an administrator to access managed Sunshine configuration.'
        }
    } finally {
        $identity.Dispose()
    }
    $target = Get-ManagedSunshineConfig
    $bytes = [IO.File]::ReadAllBytes($target)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
    $encoding = [Text.UTF8Encoding]::new($hasBom, $true)
    $offset = if ($hasBom) { 3 } else { 0 }
    $configuration = $encoding.GetString($bytes, $offset, $bytes.Length - $offset)
    $current = Get-StreamPrivacyConfig $configuration

    switch ($PSCmdlet.ParameterSetName) {
        'Enable' { $updated = New-StreamPrivacyConfig $configuration $VirtualDisplayId $Mode }
        'Disable' { $updated = $current.Original }
        default {
            if ($current.ManagedDisplay) {
                Write-Output "MatchDesk stream display profile $($current.Mode) is configured for $($current.ManagedDisplay.ToString('B'))."
                if ($current.HasExternalSettings) {
                    Write-Warning 'External settings conflict with this profile. Review Sunshine configuration before streaming.'
                }
            } elseif ($current.HasExternalSettings) {
                Write-Output 'Sunshine display options are configured outside MatchDesk.'
            } else {
                Write-Output 'MatchDesk stream privacy is not configured.'
            }
            return
        }
    }

    $changed = $updated -cne $configuration
    if ($changed -and -not $PSCmdlet.ShouldProcess($target, 'Change only the MatchDesk stream privacy block')) { return }

    $restart = $null
    if ($RestartSunshine -and $PSCmdlet.ShouldProcess('SunshineService', 'Restart the managed service')) {
        $restart = {
            Restart-Service -Name SunshineService -ErrorAction Stop
            (Get-Service -Name SunshineService).WaitForStatus('Running', [TimeSpan]::FromSeconds(15))
        }
    }
    Invoke-StreamDisplayProfileChange $target $bytes $configuration $updated $encoding $restart
    if ($changed -and -not $restart) {
        Write-Output 'Configuration saved. End active streams and restart SunshineService before using it.'
    }
}
