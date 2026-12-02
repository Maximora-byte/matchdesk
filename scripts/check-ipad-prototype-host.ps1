#Requires -Version 5.1
<#
.SYNOPSIS
Checks the Windows host for RustDesk identity, direct access and Sunshine discovery.
.DESCRIPTION
Probes only this machine. Run with -Address set to a local interface IP to
check the LAN binding. RustDesk IDs, log contents and GameStream response
bodies are withheld. The HTTPS probe sends no client certificate, which
Sunshine normally requires. iPad connectivity and pairing require a device test.
#>
[CmdletBinding()]
param(
    [ipaddress]$Address = [ipaddress]::Loopback,

    [ValidateRange(6, 65535)]
    [int]$GameStreamPort = 47989,

    [ValidateRange(1, 65535)]
    [int]$DirectAccessPort = 21118
)

if (-not [ipaddress]::IsLoopback($Address)) {
    $localAddresses = Get-NetIPAddress -ErrorAction Stop | Select-Object -ExpandProperty IPAddress
    if ($Address.IPAddressToString -notin $localAddresses) {
        throw 'Address must be a loopback or IP address assigned to this Windows host.'
    }
}

function Get-GameStreamStatus {
    param(
        [string]$Curl,
        [string]$Url,
        [switch]$Https
    )

    if (-not $Curl) {
        return 'CurlUnavailable'
    }

    $curlOptions = @('-q', '--silent', '--noproxy', '*', '--connect-timeout', '2',
        '--max-time', '4', '--max-filesize', '65536')
    if ($Https) {
        # Sunshine uses a self-signed host certificate. This probe only checks
        # the local endpoint and sends no credentials or client certificate.
        $curlOptions += '--insecure'
    }

    $response = & $Curl @curlOptions --url $Url 2>$null | Out-String
    switch ($LASTEXITCODE) {
        0 {
            if ($response -match '<root\b[^>]*\bstatus_code="200"' -and
                $response -match '<appversion>' -and $response -match '<PairStatus>[01]</PairStatus>') {
                return 'ServerInfo'
            }
            if ($Https -and $response -match '<root\b[^>]*\bstatus_code="401"') {
                return 'ClientCertificateRequired'
            }
            return 'UnexpectedResponse'
        }
        7 { return 'ConnectionFailed' }
        28 { return 'TimedOut' }
        35 { return 'TlsHandshakeFailed' }
        56 { return 'ConnectionClosed' }
        60 { return 'TlsCertificateRejected' }
        default { return "CurlExit$LASTEXITCODE" }
    }
}

$rustDeskService = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
$rustDeskProcess = @(Get-Process -Name rustdesk -ErrorAction SilentlyContinue)
$rustDeskExe = Join-Path $env:ProgramFiles 'RustDesk\RustDesk.exe'
$rustDeskId = ''
if (Test-Path -LiteralPath $rustDeskExe -PathType Leaf) {
    $rustDeskId = & $rustDeskExe --get-id 2>$null | Out-String
}

# RustDesk logs this marker when a rendezvous registration response arrives.
# Logging may be quiet or service logs may require a different Windows account.
$rendezvousReply = $false
if ($rustDeskProcess.Count -gt 0 -and $env:APPDATA) {
    $cutoff = (Get-Date).AddMinutes(-10)
    $logPath = Join-Path $env:APPDATA 'RustDesk\log'
    $logs = Get-ChildItem -LiteralPath $logPath -Filter '*CURRENT.log' -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object LastWriteTime -ge $cutoff
    foreach ($log in $logs) {
        $recentLines = Get-Content -LiteralPath $log.FullName -Tail 200 -ErrorAction SilentlyContinue
        foreach ($line in $recentLines) {
            if ($line -match '^\[(?<time>[^\]]+)\].*Latency of \S+: \d+(?:\.\d+)?ms') {
                $time = [datetimeoffset]::MinValue
                if ([datetimeoffset]::TryParse($Matches.time, [ref]$time) -and $time -ge $cutoff) {
                    $rendezvousReply = $true
                    break
                }
            }
        }
        if ($rendezvousReply) { break }
    }
}

$gameStreamHost = $Address.IPAddressToString
if ($Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
    $gameStreamHost = "[$($gameStreamHost.Replace('%', '%25'))]"
}
$curl = Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$httpsPort = $GameStreamPort - 5
$wildcardAddress = if ($Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
    '::'
} else {
    '0.0.0.0'
}
$httpsListener = Get-NetTCPConnection -LocalPort $httpsPort -State Listen -ErrorAction SilentlyContinue |
    Where-Object LocalAddress -in $Address.IPAddressToString, $wildcardAddress |
    Select-Object -First 1
$rustDeskProcessIds = @($rustDeskProcess | Select-Object -ExpandProperty Id)
$directListener = Get-NetTCPConnection -LocalPort $DirectAccessPort -State Listen -ErrorAction SilentlyContinue |
    Where-Object {
        $_.OwningProcess -in $rustDeskProcessIds -and
            $_.LocalAddress -in $Address.IPAddressToString, $wildcardAddress, "::"
    } |
    Select-Object -First 1
$result = [ordered]@{
    RustDesk = [ordered]@{
        ServiceStatus = if ($rustDeskService) { $rustDeskService.Status.ToString() } else { 'Missing' }
        ProcessCount = $rustDeskProcess.Count
        LocalIdPresent = $rustDeskId.Trim() -match '^[A-Za-z0-9_-]{3,64}$'
        RecentRendezvousReplyObserved = $rendezvousReply
        DirectAccessPort = $DirectAccessPort
        DirectAccessListenerPresent = $null -ne $directListener
    }
    GameStream = [ordered]@{
        Address = $Address.IPAddressToString
        HttpPort = $GameStreamPort
        HttpStatus = Get-GameStreamStatus -Curl $curl.Source -Url "http://${gameStreamHost}:${GameStreamPort}/serverinfo"
        HttpsPort = $httpsPort
        HttpsTcpListenerPresent = $null -ne $httpsListener
        HttpsStatus = Get-GameStreamStatus -Curl $curl.Source -Url "https://${gameStreamHost}:${httpsPort}/serverinfo"
    }
}
$result | ConvertTo-Json -Depth 3
