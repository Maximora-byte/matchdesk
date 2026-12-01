$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Set-StreamPrivacy.ps1')

$displayId = [Guid]'39b658f1-2a7e-43c8-bd5d-7d3afd24cc73'
$original = "# retained comment`r`nsunshine_name = MatchDesk PC`r`nupnp = disabled"
$enabled = New-StreamPrivacyConfig $original $displayId
$configuration = Get-StreamPrivacyConfig $enabled
if ($configuration.ManagedDisplay -ne $displayId -or $configuration.Mode -ne 'Privacy' -or
    $configuration.HasExternalSettings) {
    throw 'Privacy config should set only the chosen display.'
}
if (-not $enabled.Contains("dd_configuration_option = ensure_only_display`r`n") -or
    -not $enabled.Contains("dd_config_revert_on_disconnect = enabled`r`n")) {
    throw 'The profile must request a single selected display and restore after disconnect.'
}
if ($configuration.Original -cne $original -or (New-StreamPrivacyConfig $enabled $displayId) -cne $enabled) {
    throw 'Enabling must be idempotent and removing the block must exactly restore unrelated settings.'
}

$extended = New-StreamPrivacyConfig $enabled $displayId Extend
$extension = Get-StreamPrivacyConfig $extended
if ($extension.ManagedDisplay -ne $displayId -or $extension.Mode -ne 'Extend' -or
    $extension.Original -cne $original -or
    $extended -notmatch 'dd_configuration_option = ensure_active' -or
    $extended -match 'ensure_only_display') {
    throw 'Switching to Extend must retain physical outputs and preserve the original display settings.'
}
if ((New-StreamPrivacyConfig $extended $displayId Extend) -cne $extended -or
    (New-StreamPrivacyConfig $extended $displayId Privacy) -cne $enabled) {
    throw 'Applying a display profile again or switching back must not duplicate its config.'
}

$external = "$original`r`noutput_name = {2ec298b8-e620-4cf3-8f2d-407e3e956184}`r`n"
try {
    New-StreamPrivacyConfig $external $displayId | Out-Null
    throw 'Expected to preserve external display settings.'
} catch {
    if ($_.Exception.Message -notlike 'Sunshine already has display settings*') { throw }
}

try {
    Get-StreamPrivacyConfig ($enabled.Replace('ensure_only_display', 'ensure_primary')) | Out-Null
    throw 'Expected to stop after an edited managed block.'
} catch {
    if ($_.Exception.Message -notlike 'The MatchDesk privacy block has been edited*') { throw }
}

$fixture = [IO.Path]::GetTempFileName()
try {
    $encoding = [Text.UTF8Encoding]::new($true, $true)
    [IO.File]::WriteAllText($fixture, $original, $encoding)
    $bytes = [IO.File]::ReadAllBytes($fixture)
    Set-StreamPrivacyFile $fixture $bytes $extended $encoding
    if ([IO.File]::ReadAllText($fixture) -cne $extended) { throw 'Expected a complete atomic update.' }
    Set-StreamPrivacyFile $fixture ([IO.File]::ReadAllBytes($fixture)) $original $encoding
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($fixture)) -cne [Convert]::ToBase64String($bytes)) {
        throw 'The original UTF-8 BOM and configuration bytes should be restored.'
    }
} finally {
    Remove-Item -LiteralPath $fixture
}

$fixture = [IO.Path]::GetTempFileName()
try {
    [IO.File]::WriteAllText($fixture, $original, $encoding)
    $restartAttempts = [Collections.Generic.List[string]]::new()
    $restart = {
        $restartAttempts.Add([IO.File]::ReadAllText($fixture))
        if ($restartAttempts.Count -eq 1) { throw 'Service failed to restart with this profile.' }
    }
    try {
        Invoke-StreamDisplayProfileChange $fixture ([IO.File]::ReadAllBytes($fixture)) $original $extended $encoding $restart
        throw 'A rolled-back profile must still report that applying it failed.'
    } catch {
        if ($_.Exception.Message -notmatch 'restored the previous configuration') { throw }
    }
    if ($restartAttempts.Count -ne 2 -or $restartAttempts[0] -cne $extended -or
        $restartAttempts[1] -cne $original -or [IO.File]::ReadAllText($fixture) -cne $original) {
        throw 'The old profile must be restored before restarting Sunshine again.'
    }
} finally {
    Remove-Item -LiteralPath $fixture
}

Write-Output 'MatchDesk stream privacy configuration checks passed.'
