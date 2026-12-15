#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Enable-4KDisplay.ps1')

function Assert-Refused([scriptblock]$Check) {
    $failed = $false
    try { & $Check | Out-Null } catch { $failed = $true }
    if (!$failed) { throw 'Unsafe change was accepted.' }
}

foreach ($source in @('', "# comment`n", "output_name = {existing}`r`ncustom = unchanged")) {
    $on = Edit-QuickSync $source
    if (!$on.Contains('encoder = quicksync') -or $on.Contains('adapter_name') -or
        !$on.Contains('hevc_mode = 0') -or !$on.Contains('av1_mode = 0')) { throw 'Unexpected encoder policy.' }
    if ((Edit-QuickSync $on) -cne $on -or (Edit-QuickSync $on -Undo) -cne $source) {
        throw 'QSV must be idempotent and reversible.'
    }
    Assert-Refused { Edit-QuickSync ($on.Replace('hevc_mode = 0', 'hevc_mode = 2')) -Undo }
}
foreach ($key in 'encoder','adapter_name','hevc_mode','av1_mode') {
    $manual = "  $key = configured"
    Assert-Refused { Edit-QuickSync $manual }
    Assert-Refused { Edit-QuickSync ([string][char]0xFEFF + $manual) }
    if ((Edit-QuickSync $manual -Undo) -cne $manual) { throw 'External settings were removed.' }
}
$mdns = [pscustomobject]@{OwningProcess=7; LocalPort=5353}
$video = [pscustomobject]@{OwningProcess=7; LocalPort=47998}
if ((Test-StreamingSockets @($mdns) @(7)) -or (Test-StreamingSockets @($video) @(8)) -or
    !(Test-StreamingSockets @($mdns,$video) @(7))) { throw 'Incorrect active stream detection.' }
if ((Get-IntelTarget @([pscustomobject]@{ Name='Intel(R) Graphics'; PNPDeviceID='PCI\VEN_8086&DEV_7D67'; ConfigManagerErrorCode=0 })) -ne 'Intel(R) Graphics') {
    throw 'Intel GPU not identified.'
}
if ((Get-IntelTarget @([pscustomobject]@{ Name='Intel(R) Graphics'; PNPDeviceID='PCI\VEN_8086&DEV_7D67'; ConfigManagerErrorCode=43 }))) {
    throw 'Disabled adapter selected.'
}
if ((Get-IntelTarget @([pscustomobject]@{ Name='Intel(R) Graphics'; PNPDeviceID='ROOT\DISPLAY\0001'; ConfigManagerErrorCode=0 }))) {
    throw 'Non-Intel device selected by its name.'
}
[xml]$model = '<vdd_settings><gpu><friendlyname>default</friendlyname></gpu><global/><resolutions/><colour><SDR10bit>false</SDR10bit><HDRPlus>true</HDRPlus><ColourFormat>YUV</ColourFormat></colour><logging><SendLogsThroughPipe>true</SendLogsThroughPipe></logging><auto_resolutions><preferred_mode><fallback_width>0</fallback_width><fallback_height>0</fallback_height></preferred_mode></auto_resolutions></vdd_settings>'
Set-DisplayModes $model 'Intel(R) Graphics'
$modes = @($model.vdd_settings.resolutions.resolution | ForEach-Object { "$($_.width)x$($_.height)@$($_.refresh_rate)" })
if ($modes[0] -ne '3840x2160@60' -or $modes -notcontains '2560x1600@120' -or
    $modes -notcontains '2420x1668@60' -or $modes -notcontains '2560x1920@60' -or
    $model.vdd_settings.gpu.friendlyname -ne 'Intel(R) Graphics') { throw 'Invalid monitor modes.' }
Write-Host 'Optional display and Quick Sync policy tests passed.'
