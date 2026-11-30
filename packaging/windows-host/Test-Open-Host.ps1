$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Open-Host.ps1')

function Assert-Equal($Actual, $Expected, [string]$Message) {
    if ($Actual -cne $Expected) { throw $Message }
}

Assert-Equal (ConvertFrom-TailscaleUnattendedPreference '{"ForceDaemon":true}') $true 'The enabled preference should be recognized.'
Assert-Equal (ConvertFrom-TailscaleUnattendedPreference '{"ForceDaemon":false}') $false 'The disabled preference should be recognized.'
Assert-Equal (ConvertFrom-TailscaleUnattendedPreference '{"ForceDaemon":"true"}') $null 'An unexpected preference type should be reported as unknown.'
Assert-Equal (ConvertFrom-TailscaleUnattendedPreference 'not JSON') $null 'Invalid CLI output should be reported as unknown.'
Assert-Equal (Invoke-TailscaleCli (Join-Path $PSScriptRoot 'Test-Nonexistent-Tailscale.exe') 'status') $null 'A process launch failure should be reported as unavailable.'

function Test-ElevatedHostLauncher { $script:elevated }
function Get-TailscaleStatus { [pscustomobject]@{ State = $script:status } }
function Invoke-TailscaleCli([string]$Executable, [string]$Arguments) {
    $script:requests.Add($Arguments)
    if ($Arguments -eq 'debug prefs') { return '{"ForceDaemon":true}' }
    if ($Arguments -eq 'set --unattended=true') { return '' }
    throw 'Unexpected Tailscale command.'
}

$script:requests = [Collections.Generic.List[string]]::new()
$script:elevated = $true
$script:status = 'Running'
Assert-Equal (Enable-TailscaleUnattended 'tailscale.exe') 'Elevated' 'An elevated launcher must not change profile ownership.'
$script:elevated = $false
$script:status = 'NeedsLogin'
Assert-Equal (Enable-TailscaleUnattended 'tailscale.exe') 'NotConnected' 'The launcher must not change an unauthenticated profile.'
Assert-Equal $script:requests.Count 0 'No Tailscale setting may be touched by these checks.'

$script:status = 'Running'
Assert-Equal (Enable-TailscaleUnattended 'tailscale.exe') 'Enabled' 'A connected owner should be able to enable unattended mode.'
Assert-Equal ($script:requests -join '|') 'set --unattended=true|debug prefs' 'The user action must write only the unattended preference and read it back.'

function Get-InstalledExecutable([string]$Product) {
    if ($Product -in 'RustDesk', 'Tailscale') { return "$Product.exe" }
}
function Get-Service {
    [CmdletBinding()]
    param([string[]]$Name)
    if ($Name -contains 'RustDesk') { return [pscustomobject]@{ Status = 'Running' } }
    if ($Name -contains 'SunshineService') { return [pscustomobject]@{ Status = 'Stopped' } }
}
function Get-TailscaleStatus { [pscustomobject]@{ State = $script:status; IPv4 = '100.70.0.21' } }
function Test-SunshineGameStreamEndpoint { $script:gameStreamResponds }

$script:requests.Clear()
$script:gameStreamResponds = $true
$script:status = 'Running'
$diag = Get-MatchDeskHostDiagnostics | ConvertTo-Json -Depth 4 | ConvertFrom-Json
Assert-Equal $diag.schemaVersion 1 'Expected a versioned diagnostic payload.'
Assert-Equal $diag.rustDesk.installed $true 'Expected RustDesk installation visibility.'
Assert-Equal $diag.rustDesk.serviceRunning $true 'Expected the RustDesk service state.'
Assert-Equal $diag.sunshine.serviceRunning $false 'The responding port is independent of the registered service state.'
Assert-Equal $diag.sunshine.localGameStreamResponds $true 'Expected the local GameStream probe.'
Assert-Equal $diag.sunshine.tcpPort 47989 'Expected the default GameStream port used by the probe.'
Assert-Equal $diag.sunshine.strictPrivacyVerified $false 'Local endpoint readiness must not assert strict privacy.'
Assert-Equal $diag.tailnet.ipv4 '100.70.0.21' 'Only a running Tailnet connection supplies an address.'

$script:status = 'NeedsLogin'
$script:gameStreamResponds = $false
$diag = Get-MatchDeskHostDiagnostics
Assert-Equal $diag.tailnet.ipv4 $null 'An unauthenticated Tailnet connection cannot advertise an address.'
Assert-Equal $diag.sunshine.localGameStreamResponds $false 'A failing probe must remain visible to callers.'
Assert-Equal $script:requests.Count 0 'Diagnostics must not change Tailnet preferences.'

Write-Host 'Windows host unattended launcher checks passed.'
