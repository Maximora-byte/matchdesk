#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Executable)
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Executable).ProviderPath
$assembly = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
$type = $assembly.GetType('MatchDisplay', $true)
$flags = [Reflection.BindingFlags]'Static, NonPublic'
# Inspect an in-memory definition only. No task registration or control signal.
$hotkeys = $assembly.GetType('HotkeyTask', $true)
$scheduler = $hotkeys.GetMethod('Connect', $flags).Invoke($null, @())
$definition = $hotkeys.GetMethod('Definition', $flags).Invoke($null, @($scheduler))
$owned = $hotkeys.GetMethod('Owned', $flags)
$settings = $definition.Settings
if (!$owned.Invoke($null, @($definition)) -or $settings.WakeToRun -or
    $settings.DisallowStartIfOnBatteries -or $settings.StopIfGoingOnBatteries -or
    $settings.ExecutionTimeLimit -ne 'PT0S' -or $settings.MultipleInstances -ne 2 -or
    $settings.RestartInterval -ne 'PT1M' -or $settings.RestartCount -ne 3 -or
    $definition.Principal.RunLevel -ne 0 -or $definition.Principal.LogonType -ne 3 -or
    $definition.Triggers.Count -ne 1 -or $definition.Triggers.Item(1).Type -ne 9 -or
    $definition.Actions.Item(1).Arguments -ne 'resident') {
    throw 'Incorrect hotkey task policy.'
}
$definition.Actions.Item(1).Arguments = 'off'
if ($owned.Invoke($null, @($definition))) { throw 'Accepted a display-switching task.' }
$definition.Actions.Item(1).Arguments = 'resident'
$definition.Actions.Item(1).Path = 'C:\unexpected\MatchDisplay.exe'
if ($owned.Invoke($null, @($definition))) { throw 'Accepted another controller.' }

$prefix = $type.GetField('Prefix', $flags).GetRawConstantValue()
$names = @($prefix + 'ready'; $prefix + 'trial'; $prefix + 'ipadProfiles')
$eventName = $type.GetMethod('EventName', $flags)
foreach ($command in $type.GetField('Commands', $flags).GetValue($null)) {
    $name = $eventName.Invoke($null, [object[]]@($command))
    if (!$name -or $name -in $names) { throw "Duplicate command/state event for $command." }
    $names += $name
}

$modes = $type.GetField('Activations', $flags).GetValue($null)
foreach ($pair in @{
    trial='3840x2160@60 SDR'; trial120='2560x1600@120 SDR'
    trialhdr='3840x2160@60 HDR'; trial120hdr='2560x1600@120 HDR'
    trialipad='2420x1668@60 SDR'; trialipad43='2560x1920@60 SDR'
}.GetEnumerator()) {
    if ($modes[$pair.Key].ToString() -cne $pair.Value) { throw "Wrong trial mode for $($pair.Key)." }
    $check = $pair.Key.Replace('trial','check').Replace('hdr','')
    if (!$type.GetMethod('IsCheck', $flags).Invoke($null, [object[]]@($check))) { throw "Missing check for $($pair.Key)." }
}
if ($modes.ContainsKey('offipad') -or $modes.ContainsKey('offipad43') -or $modes['off'] -ne $modes['trial']) {
    throw 'New tablet modes require timed confirmation and F10 must still select 4K60.'
}

# Use a random event, never a live display session or any real controller commands.
$acquire = $type.GetMethod('AcquireDisplayLease', $flags)
$testName = 'Local\MatchDesk.Test.' + [Guid]::NewGuid().ToString('N')
$lease = $acquire.Invoke($null, [object[]]@($testName))
$watchdog = [Threading.EventWaitHandle]::OpenExisting($testName)
try {
    $lease.Dispose()
    $busy = $false
    try { $acquire.Invoke($null, [object[]]@($testName)).Dispose() }
    catch { $busy = $_.Exception.GetBaseException() -is [InvalidOperationException] }
    if (!$busy) { throw 'A second virtual display writer bypassed the watchdog.' }
} finally { $watchdog.Dispose() }
$acquire.Invoke($null, [object[]]@($testName)).Dispose()

$registration = $type.GetMethod('ManagedRegistration', $flags)
$node = 'ROOT\DISPLAY\0002'
$stage = [IO.Path]::Combine([Environment]::GetFolderPath('ProgramFiles'), 'RustDesk Windows Host\Display4K\managed-00112233445566778899aabbccddeeff')
if (!$registration.Invoke($null, [object[]]@($node,$stage))) { throw 'Valid managed registration was rejected.' }
foreach ($invalid in 'ROOT\DISPLAY\ABCD','ROOT\OTHER\0002','ROOT\DISPLAY\00020') {
    if ($registration.Invoke($null, [object[]]@($invalid,$stage))) { throw 'Accepted foreign device.' }
}
foreach ($invalid in "$stage\..",$stage.Substring(0,$stage.Length-1),$stage.Replace('managed-','outside-')) {
    if ($registration.Invoke($null, [object[]]@($node,$invalid))) { throw 'Accepted foreign configuration.' }
}

# No command events are sent. The CI runner can lack a desktop or a virtual driver.
foreach ($query in 'status','check','checkipad','checkipad43') {
    $start = [Diagnostics.ProcessStartInfo]::new($exe, $query)
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.CreateNoWindow = $true
    $process = [Diagnostics.Process]::Start($start)
    try {
        if (!$process.WaitForExit(20000)) { throw "Timed out reading $query." }
        if ($process.ExitCode -ne 0) {
            if ($process.ExitCode -eq 1 -and ($query.StartsWith('check') -or ![Environment]::UserInteractive)) { continue }
            throw "Could not query display state: $($process.StandardError.ReadToEnd())"
        }
        $report = $process.StandardOutput.ReadToEnd()
        if ($report -notmatch '^mttController=(True|False) trial=(True|False) active=(True|False) managed=(True|False)\r?\n' -or
            $report -notmatch '(?m)^ipadProfiles=(True|False) installed=(True|False) foreign=(True|False)\r?$' -or
            $report -notmatch '(?m)^snapshot=(True|False)\r?$') { throw "Invalid $query output." }
        if ($query.StartsWith('check') -and
            ($report -notmatch 'iPad11 (validated modes=|unavailable:)' -or $report -notmatch 'iPad43 (validated modes=|unavailable:)')) {
            throw "Missing tablet results in $query output."
        }
    } finally { $process.Dispose() }
}
Write-Host 'Display command isolation, ownership and read-only diagnostics passed.'
