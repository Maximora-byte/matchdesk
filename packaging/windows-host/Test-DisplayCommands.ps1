#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Executable)
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Executable).ProviderPath
$assembly = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
$type = $assembly.GetType('MatchDisplay', $true)
$flags = [Reflection.BindingFlags]'Static, NonPublic'
$prefix = $type.GetField('Prefix', $flags).GetRawConstantValue()
$names = @($prefix + 'ready'; $prefix + 'trial')
$eventName = $type.GetMethod('EventName', $flags)
foreach ($command in $type.GetField('Commands', $flags).GetValue($null)) {
    $name = $eventName.Invoke($null, [object[]]@($command))
    if (!$name -or $name -in $names) { throw "Duplicate command/state event for $command." }
    $names += $name
}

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
foreach ($query in 'status','check') {
    $start = [Diagnostics.ProcessStartInfo]::new($exe, $query)
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.CreateNoWindow = $true
    $process = [Diagnostics.Process]::Start($start)
    try {
        if (!$process.WaitForExit(20000)) { throw "Timed out reading $query." }
        if ($process.ExitCode -ne 0) {
            if ($process.ExitCode -eq 1 -and ($query -eq 'check' -or ![Environment]::UserInteractive)) { continue }
            throw "Could not query display state: $($process.StandardError.ReadToEnd())"
        }
        $report = $process.StandardOutput.ReadToEnd()
        if ($report -notmatch '^mttController=(True|False) trial=(True|False) active=(True|False) managed=(True|False)\r?\n' -or
            $report -notmatch '(?m)^snapshot=(True|False)\r?$') { throw "Invalid $query output." }
    } finally { $process.Dispose() }
}
Write-Host 'Display command isolation, ownership and read-only diagnostics passed.'
