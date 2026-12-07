$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Open-Host.ps1')

function Assert-Equal($Actual, $Expected, [string]$Message) {
    if ($Actual -cne $Expected) { throw $Message }
}

Assert-Equal (ConvertFrom-MatchDeskTailnetStatus '{"state":"Running","ipv4":"100.70.0.21"}').IPv4 '100.70.0.21' 'Expected the embedded node address.'
Assert-Equal (ConvertFrom-MatchDeskTailnetStatus '{"state":"NeedsLogin","ipv4":"100.70.0.21"}').IPv4 '' 'A node awaiting login cannot be advertised.'
Assert-Equal (ConvertFrom-MatchDeskTailnetStatus '{"state":"Running","ipv4":"192.168.0.10"}').IPv4 '' 'Only Tailnet addresses can be advertised.'
Assert-Equal (Get-MatchDeskTailnetLoginUrl 'https://login.tailscale.com/a/example') 'https://login.tailscale.com/a/example' 'Expected the official authorization page.'
Assert-Equal (Get-MatchDeskTailnetLoginUrl 'https://login.tailscale.com@sample.invalid/a/example') $null 'Unexpected authorization origins must not be opened.'

function Get-InstalledExecutable([string]$Product) {
    if ($Product -eq 'RustDesk') { return "$Product.exe" }
}
function Get-Service {
    [CmdletBinding()]
    param([string[]]$Name)
    if ($Name -contains 'RustDesk') { return [pscustomobject]@{ Status = 'Running' } }
    if ($Name -contains 'SunshineService') { return [pscustomobject]@{ Status = 'Stopped' } }
}
function Get-MatchDeskTailnetStatus { [pscustomobject]@{ State = $script:status; IPv4 = '100.70.0.21' } }
function Test-SunshineGameStreamEndpoint { $script:gameStreamResponds }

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

Write-Host 'Windows host unattended launcher checks passed.'
