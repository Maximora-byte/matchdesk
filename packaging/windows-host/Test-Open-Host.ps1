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

Write-Host 'Windows host unattended launcher checks passed.'
