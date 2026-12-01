#Requires -Version 7.4
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('privacy-confirmation', 'request-identity')][string]$Candidate,
    [Parameter(Mandatory)][string]$ArtifactDirectory
)

$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
        $env:RUNNER_OS -cne 'Windows' -or -not [Environment]::Is64BitOperatingSystem) {
    throw 'This test runs only on a disposable GitHub-hosted x64 Windows runner.'
}
if ((Get-Service -Name SunshineService,SunshineSvc -ErrorAction SilentlyContinue) -or
        (Get-Process -Name sunshine -ErrorAction SilentlyContinue) -or
        (Test-Path -LiteralPath (Join-Path $env:ProgramData 'MatchDeskDisplayRecovery'))) {
    throw 'This test requires a clean runner and fresh standalone Sunshine state.'
}
function Write-SmokeSummary([string]$Message) {
    Write-Host $Message
    if ($env:GITHUB_STEP_SUMMARY) { Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $Message }
}
Add-Type -Path (Join-Path $PSScriptRoot 'PairedAdmissionSmokeInterop.cs')
try {
    $before = [PairedAdmissionSmokeInterop]::Fingerprint()
} catch {
    Write-SmokeSummary "### Paired HTTPS test not entered. The runner could not read its active Windows display topology: $($_.Exception.Message). Sunshine did not start."
    return
}

$verifyIdentity = $Candidate -ceq 'request-identity'
if ($verifyIdentity) {
    $sourceCommit = '464d349c686e2519cf6a8edef341daecf0eb643c'
    $archiveHash = 'f85f729f8c84b07a7231bf93976c5821cc50f1aa9010847865152c2122b9964b'
    $binaryHash = '9a693c6c5abdbe722a3e42f35275635435cefa429f1d702f974f0b7650d5d7bf'
} else {
    $sourceCommit = 'e2bbab321131b8e1001290d280421b0b66d74d58'
    $archiveHash = '8cbafe9d691b81ee65224994e38cd28f51dcd227b40278268e416d57dec62844'
    $binaryHash = 'cb842597e800823ee07c83ae81d3c1ac96c70fa2cd731847fef9fe5719c652eb'
}
$manifest = Get-Content -Raw -LiteralPath (Join-Path $ArtifactDirectory 'sunshine-candidate.json') | ConvertFrom-Json
if ($manifest.sourceCommit -cne $sourceCommit -or $manifest.schemaVersion -ne 1 -or
        $manifest.ownerProtocol -cne 'matchdesk-display-owner-v1' -or $manifest.architecture -cne 'x64' -or
        $manifest.archiveFile -cne 'MatchDesk-Sunshine-Paired-Trial-x64.zip' -or $manifest.candidateFile -cne 'Sunshine/sunshine.exe' -or
        $manifest.archiveSha256 -cne $archiveHash -or $manifest.candidateSha256 -cne $binaryHash) {
    throw 'Unexpected Sunshine candidate manifest.'
}
$archive = Join-Path $ArtifactDirectory $manifest.archiveFile
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ine $manifest.archiveSha256) {
    throw 'Sunshine archive hash mismatch.'
}
$work = Join-Path $env:RUNNER_TEMP ('matchdesk-paired-https-' + [Guid]::NewGuid().ToString('N'))
Expand-Archive -LiteralPath $archive -DestinationPath $work
$binary = Join-Path $work $manifest.candidateFile
if ((Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash -ine $manifest.candidateSha256) {
    throw 'Extracted Sunshine executable hash mismatch.'
}
Write-SmokeSummary "Verified $Candidate candidate and archive at $sourceCommit."
$videoControllers = @(Get-CimInstance Win32_VideoController)
$nvapi = @("$env:SystemRoot/System32/nvapi64.dll", (Join-Path (Split-Path -Parent $binary) 'nvapi64.dll'))
if (($videoControllers | Where-Object { $_.Name -match 'NVIDIA' -or $_.AdapterCompatibility -match 'NVIDIA' }) -or
        ($nvapi | Where-Object { Test-Path -LiteralPath $_ })) {
    Write-SmokeSummary '### Paired HTTPS test not entered. NVIDIA API or hardware was detected. Sunshine startup can change NVIDIA profile settings.'
    return
}
if (Get-NetFirewallProfile -PolicyStore ActiveStore | Where-Object { $_.Enabled -ne 'True' }) {
    throw 'The disposable loopback runner must have Windows Firewall enabled.'
}

function New-SmokeCertificate([string]$Subject, [bool]$Server) {
    $key = [Security.Cryptography.RSA]::Create(2048)
    $req = [Security.Cryptography.X509Certificates.CertificateRequest]::new(
        "CN=$Subject", $key, [Security.Cryptography.HashAlgorithmName]::SHA256,
        [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $use = [Security.Cryptography.X509Certificates.X509KeyUsageFlags]'DigitalSignature, KeyEncipherment'
    $req.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new($use, $true))
    $ekus = [Security.Cryptography.OidCollection]::new()
    $eku = if ($Server) { '1.3.6.1.5.5.7.3.1' } else { '1.3.6.1.5.5.7.3.2' }
    $null = $ekus.Add([Security.Cryptography.Oid]::new($eku))
    $req.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($ekus, $false))
    if ($Server) {
        $san = [Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
        $san.AddIpAddress([Net.IPAddress]::Loopback)
        $req.CertificateExtensions.Add($san.Build())
    }
    $cert = $req.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-5), [DateTimeOffset]::UtcNow.AddHours(2))
    [pscustomobject]@{ Key = $key; Cert = $cert }
}

function Get-CertificateSignature([Security.Cryptography.X509Certificates.X509Certificate2]$Certificate) {
    $reader = [System.Formats.Asn1.AsnReader]::new($Certificate.RawData, [System.Formats.Asn1.AsnEncodingRules]::DER)
    $sequence = $reader.ReadSequence()
    $null = $sequence.ReadEncodedValue()
    $null = $sequence.ReadEncodedValue()
    $unused = 0
    $signature = $sequence.ReadBitString([ref]$unused)
    if ($unused -ne 0) { throw 'Unexpected X.509 signature encoding.' }
    return ,$signature
}

function Get-SmokeXml($Client, [string]$Origin, [string]$Endpoint, [hashtable]$Query = @{}) {
    $encoded = @($Query.GetEnumerator() | ForEach-Object {
        '{0}={1}' -f [Uri]::EscapeDataString([string]$_.Key), [Uri]::EscapeDataString([string]$_.Value)
    }) -join '&'
    [xml]$Client.GetStringAsync("$Origin/$($Endpoint)?$encoded").GetAwaiter().GetResult()
}

function Assert-PairingReply([xml]$Response) {
    if ($Response.root.status_code -ne '200' -or $Response.root.paired -ne '1') {
        throw 'The documented pairing exchange did not return success.'
    }
}

function Connect-SmokeClient($Plain, $Paired, [string]$Http, [string]$Https, [string]$Identity, [string]$Pin, $Server, $Client) {
    # Use the public GameStream PIN exchange. The server cert was pinned before pairing.
    $salt = [Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
    $derived = [Security.Cryptography.SHA256]::HashData([byte[]]($salt + [Text.Encoding]::ASCII.GetBytes($Pin)))
    $aes = [Security.Cryptography.Aes]::Create()
    $aes.Key = [byte[]]$derived[0..15]
    $padding = [Security.Cryptography.PaddingMode]::None
    try {
        $reply = Get-SmokeXml $Plain $Http 'pair' @{
            phrase = 'getservercert'; uniqueid = $Identity; devicename = 'MatchDesk loopback smoke'
            salt = [Convert]::ToHexString($salt)
            clientcert = [Convert]::ToHexString([Text.Encoding]::ASCII.GetBytes($Client.Cert.ExportCertificatePem()))
        }
        Assert-PairingReply $reply
        $presented = [Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPem(
            [Text.Encoding]::ASCII.GetString([Convert]::FromHexString($reply.root.plaincert)))
        try {
            if ([Convert]::ToHexString($presented.RawData) -cne [Convert]::ToHexString($Server.Cert.RawData)) {
                throw 'The pairing certificate did not match the preconfigured TLS identity.'
            }
        } finally { $presented.Dispose() }
        $challenge = [Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
        $reply = Get-SmokeXml $Plain $Http 'pair' @{
            uniqueid = $Identity; clientchallenge = [Convert]::ToHexString($aes.EncryptEcb($challenge, $padding))
        }
        Assert-PairingReply $reply
        $payload = $aes.DecryptEcb([Convert]::FromHexString($reply.root.challengeresponse), $padding)
        if ($payload.Length -ne 48) { throw 'Unexpected GameStream pairing challenge length.' }
        $serverChallenge = [byte[]]$payload[32..47]
        $clientSecret = [Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
        $clientProof = [Security.Cryptography.SHA256]::HashData([byte[]]($serverChallenge + (Get-CertificateSignature $Client.Cert) + $clientSecret))
        $reply = Get-SmokeXml $Plain $Http 'pair' @{
            uniqueid = $Identity; serverchallengeresp = [Convert]::ToHexString($aes.EncryptEcb($clientProof, $padding))
        }
        Assert-PairingReply $reply
        $signedSecret = [Convert]::FromHexString($reply.root.pairingsecret)
        if ($signedSecret.Length -le 16) { throw 'Expected a signed GameStream server secret.' }
        $serverSecret = [byte[]]$signedSecret[0..15]
        $serverSignature = [byte[]]$signedSecret[16..($signedSecret.Length-1)]
        $serverHash = [Security.Cryptography.SHA256]::HashData([byte[]]($challenge + (Get-CertificateSignature $Server.Cert) + $serverSecret))
        if ([Convert]::ToHexString($serverHash) -cne [Convert]::ToHexString([byte[]]$payload[0..31]) -or
                -not $Server.Key.VerifyData($serverSecret, $serverSignature, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)) {
            throw 'The GameStream host failed its PIN and certificate proof.'
        }
        $clientSignature = $Client.Key.SignData($clientSecret, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
        Assert-PairingReply (Get-SmokeXml $Plain $Http 'pair' @{
            uniqueid = $Identity; clientpairingsecret = [Convert]::ToHexString([byte[]]($clientSecret + $clientSignature))
        })
        Assert-PairingReply (Get-SmokeXml $Paired $Https 'pair' @{ phrase = 'pairchallenge'; uniqueid = $Identity })
    } finally { $aes.Dispose() }
}

function Assert-PrivacyRefusal([xml]$Response, [string]$SessionField) {
    if ($Response.root.status_code -ne '503' -or [string]$Response.root.$SessionField -ne '0' -or
            $Response.root.status_message -ne 'The requested strict display privacy could not be confirmed' -or
            $null -ne $Response.root.MatchDeskPrivacyState) {
        throw "Expected explicit privacy refusal in $SessionField; received $($Response.OuterXml)."
    }
}

function Assert-DisabledAndRevokedClient($Server, $Transport, [string]$WebUi, [string]$GameStream,
        [string]$UserName, [string]$Password, [hashtable]$Request) {
    $admin = [PairedAdmissionSmokeInterop]::CreatePinnedClient($Server.Cert, $Transport)
    try {
        $basic = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("${UserName}:$Password"))
        $admin.DefaultRequestHeaders.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Basic', $basic)
        $admin.DefaultRequestHeaders.Add('Origin', $WebUi)
        $listed = $admin.GetStringAsync("$WebUi/api/clients/list").GetAwaiter().GetResult() | ConvertFrom-Json
        $clients = @($listed.named_certs)
        if (-not $listed.status -or $clients.Count -ne 1 -or -not $clients[0].enabled -or -not $clients[0].uuid) {
            throw 'The temporary state must contain exactly one enabled synthetic client.'
        }
        $operations = @(
            @{ Endpoint = 'update'; Body = @{ uuid = $clients[0].uuid; enabled = $false }; Name = 'Disabled' },
            @{ Endpoint = 'unpair'; Body = @{ uuid = $clients[0].uuid }; Name = 'Revoked' }
        )
        foreach ($operation in $operations) {
            $tokenReply = $admin.GetStringAsync("$WebUi/api/csrf-token").GetAwaiter().GetResult() | ConvertFrom-Json
            if (-not $tokenReply.csrf_token) { throw 'The synthetic administrator did not get a CSRF token.' }
            $null = $admin.DefaultRequestHeaders.Remove('X-CSRF-Token')
            $admin.DefaultRequestHeaders.Add('X-CSRF-Token', $tokenReply.csrf_token)
            $content = [Net.Http.StringContent]::new(($operation.Body | ConvertTo-Json -Compress), [Text.Encoding]::UTF8, 'application/json')
            $response = $admin.PostAsync("$WebUi/api/clients/$($operation.Endpoint)", $content).GetAwaiter().GetResult()
            try {
                $updated = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
                if (-not $response.IsSuccessStatusCode -or -not $updated.status) {
                    throw "The official $($operation.Endpoint) operation did not succeed."
                }
            } finally {
                $response.Dispose()
                $content.Dispose()
            }
            $newConnection = [PairedAdmissionSmokeInterop]::CreatePinnedClient($Server.Cert, $Transport)
            try {
                $denied = Get-SmokeXml $newConnection $GameStream 'launch' $Request
                if ($denied.root.status_code -ne '401' -or $denied.root.status_message -notmatch '^The client is not authorized\.' -or
                        $null -ne $denied.root.MatchDeskPrivacyState) {
                    throw "$($operation.Name) synthetic client did not receive an authorization refusal."
                }
            } finally { $newConnection.Dispose() }
        }
        Write-SmokeSummary 'Disabling and unpairing the same synthetic identity through the authenticated host API each denied a fresh launch request.'
    } finally { $admin.Dispose() }
}

$server = New-SmokeCertificate -Subject 'MatchDesk loopback host' -Server $true
$client = New-SmokeCertificate -Subject 'MatchDesk loopback client' -Server $false
$serverCertPath = Join-Path $work 'host.pem'
$serverKeyPath = Join-Path $work 'host-key.pem'
[IO.File]::WriteAllText($serverCertPath, $server.Cert.ExportCertificatePem())
[IO.File]::WriteAllText($serverKeyPath, $server.Key.ExportPkcs8PrivateKeyPem())
$pinCode = [Security.Cryptography.RandomNumberGenerator]::GetInt32(1000, 10000).ToString()
$pinPath = Join-Path $work 'pin.txt'
[IO.File]::WriteAllText($pinPath, $pinCode + [Environment]::NewLine)

$appPath = Join-Path $work 'apps.json'
$appMarker = Join-Path $work 'app-started.txt'
$fixturePath = Join-Path $work 'app.ps1'
@('param([string]$Marker)', '[IO.File]::WriteAllText($Marker, "started")', 'Start-Sleep -Seconds 30') |
    Set-Content -LiteralPath $fixturePath -Encoding ascii
$appName = 'Paired admission fixture'
$desktopName = 'Paired admission desktop'
$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$appCommand = '"{0}" -NoProfile -NonInteractive -File "{1}" -Marker "{2}"' -f $ps, $fixturePath, $appMarker
@{ env = @{}; apps = @(
    @{ name = $appName; cmd = $appCommand; 'working-dir' = $work; 'auto-detach' = $false },
    @{ name = $desktopName; cmd = '' }
) } |
    ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $appPath -Encoding utf8NoBOM

$basePort = 48089
$tcpPorts = @(($basePort - 5), $basePort, ($basePort + 1), ($basePort + 21))
if (Get-NetTCPConnection -State Listen -LocalPort $tcpPorts -ErrorAction SilentlyContinue) {
    throw 'A fixture TCP port is already in use.'
}
$http = "http://127.0.0.1:$basePort"
$https = "https://127.0.0.1:$($basePort - 5)"
$webUi = "https://127.0.0.1:$($basePort + 1)"
$requiredListeners = @(($basePort - 5), $basePort)
if ($verifyIdentity) { $requiredListeners += ($basePort + 1) }
$config = Join-Path $work 'sunshine.conf'
$adminName = 'matchdesk-smoke-admin'
$adminPassword = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(16))
@(
    'sunshine_name = MatchDesk Loopback Fixture', "port = $basePort", 'address_family = ipv4', 'bind_address = 127.0.0.1',
    'origin_web_ui_allowed = pc', 'upnp = disabled', 'system_tray = disabled', 'controller = disabled',
    'keyboard = disabled', 'mouse = disabled', 'encoder = software', 'matchdesk_strict_display = disabled',
    'dd_configuration_option = disabled',
    "cert = $serverCertPath", "pkey = $serverKeyPath", "file_apps = $appPath",
    "file_state = $(Join-Path $work 'pairing.json')", "credentials_file = $(Join-Path $work 'credentials.json')"
) | Set-Content -LiteralPath $config -Encoding utf8NoBOM

$plainHandler = [Net.Http.HttpClientHandler]::new()
$plainHandler.UseProxy = $false
$plainHandler.AllowAutoRedirect = $false
$plain = [Net.Http.HttpClient]::new($plainHandler)
$plain.Timeout = [TimeSpan]::FromSeconds(5)
# Schannel needs a Windows key container for the client cert. Dispose the user-scoped
# imported cert after the test; the fresh PFX stays in memory.
$pfxPassword = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(16))
$pfx = $client.Cert.Export([Security.Cryptography.X509Certificates.X509ContentType]::Pfx, $pfxPassword)
$clientTransport = [Security.Cryptography.X509Certificates.X509Certificate2]::new(
    $pfx, $pfxPassword, [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::UserKeySet)
[Array]::Clear($pfx)
$paired = [PairedAdmissionSmokeInterop]::CreatePinnedClient($server.Cert, $clientTransport)
$process = $null
$firewall = 'MatchDeskLoopback-' + [Guid]::NewGuid()
try {
    $firewallOptions = @{
        Name = $firewall; DisplayName = $firewall; Program = $binary
        Direction = 'Outbound'; Action = 'Block'; Profile = 'Any'
        RemoteAddress = @('0.0.0.0-126.255.255.255','128.0.0.0-255.255.255.255','::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff')
    }
    $null = New-NetFirewallRule @firewallOptions
    if ($verifyIdentity) {
        # The documented credentials command exits before display and network initialization.
        $provisionArgs = @{
            FilePath = $binary
            ArgumentList = @(('"{0}"' -f $config), '--creds', $adminName, $adminPassword)
            WorkingDirectory = Split-Path -Parent $binary
            WindowStyle = 'Hidden'
            PassThru = $true
        }
        $provision = Start-Process @provisionArgs
        try {
            if (-not $provision.WaitForExit(10000)) {
                $provision.Kill()
                throw 'Timed out creating disposable administrator credentials.'
            }
            if ($provision.ExitCode -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $work 'credentials.json'))) {
                throw 'Could not create the disposable administrator credentials.'
            }
        } finally { $provision.Dispose() }
    }
    $start = @{
        FilePath = $binary; ArgumentList = @('-0', ('"{0}"' -f $config))
        WorkingDirectory = Split-Path -Parent $binary; RedirectStandardInput = $pinPath
        RedirectStandardOutput = Join-Path $work 'stdout.txt'; RedirectStandardError = Join-Path $work 'stderr.txt'
        WindowStyle = 'Hidden'; PassThru = $true
    }
    $process = Start-Process @start
    $ready = $false
    $deadline = [DateTime]::UtcNow.AddSeconds(25)
    while (-not $ready -and [DateTime]::UtcNow -lt $deadline -and -not $process.HasExited) {
        try {
            $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $requiredListeners -OwningProcess $process.Id -ErrorAction SilentlyContinue)
            $ready = $listeners.Count -eq $requiredListeners.Count -and ($listeners | Where-Object LocalAddress -ne '127.0.0.1').Count -eq 0 -and
                (Get-SmokeXml $plain $http 'serverinfo').root.status_code -eq '200'
        } catch { $ready = $false }
        if (-not $ready) { Start-Sleep -Milliseconds 350 }
    }
    if (-not $ready) {
        Get-Content -LiteralPath (Join-Path $work 'stdout.txt') -Tail 25 -ErrorAction SilentlyContinue
        Get-Content -LiteralPath (Join-Path $work 'stderr.txt') -Tail 25 -ErrorAction SilentlyContinue
        throw 'Sunshine did not expose the configured loopback GameStream endpoint.'
    }
    if ([PairedAdmissionSmokeInterop]::Fingerprint() -cne $before) { throw 'Starting Sunshine changed the active display topology.' }

    $identity = [Guid]::NewGuid().ToString('N')
    Connect-SmokeClient $plain $paired $http $https $identity $pinCode $server $client
    $info = Get-SmokeXml $paired $https 'serverinfo' @{ uniqueid = $identity }
    if ($info.root.PairStatus -ne '1' -or $null -ne $info.root.MatchDeskPrivacyPolicy -or
            $null -ne $info.root.MatchDeskPrivacyState) {
        throw 'Authenticated strict-disabled server info must omit strict privacy policy and confirmation.'
    }
    $apps = Get-SmokeXml $paired $https 'applist' @{ uniqueid = $identity }
    $appId = ($apps.root.App | Where-Object { $_.AppTitle -eq $appName } | Select-Object -First 1).ID
    $desktopId = ($apps.root.App | Where-Object { $_.AppTitle -eq $desktopName } | Select-Object -First 1).ID
    if (-not $appId -or -not $desktopId) { throw 'The authenticated app list did not contain both fixtures.' }
    $request = @{
        uniqueid = $identity; appid = $appId; mode = '640x480x30'; localAudioPlayMode = '0'
        rikey = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(16))
        rikeyid = '10101'; matchDeskRequirePrivacy = '1'
    }
    Assert-PrivacyRefusal (Get-SmokeXml $paired $https 'launch' $request) 'gamesession'
    if ((Test-Path -LiteralPath $appMarker) -or [PairedAdmissionSmokeInterop]::Fingerprint() -cne $before) {
        throw 'A refused launch started the fixture or changed topology.'
    }
    Write-SmokeSummary 'Fresh certificate pairing and pinned HTTPS succeeded. Strict-disabled serverinfo omitted privacy fields and explicit protected launch was refused before app start or display changes.'

    $request.Remove('matchDeskRequirePrivacy')
    # The supported commandless Desktop entry creates an idle session without launching any process.
    $request.appid = $desktopId
    $ordinary = Get-SmokeXml $paired $https 'launch' $request
    if ($null -ne $ordinary.root.MatchDeskPrivacyState) { throw 'An ordinary launch reported strict privacy confirmation.' }
    if ($ordinary.root.status_code -eq '200' -and $ordinary.root.gamesession -eq '1') {
        $running = (Get-SmokeXml $paired $https 'serverinfo' @{ uniqueid = $identity }).root.currentgame
        if ($running -ne $desktopId) {
            throw 'Ordinary launch did not create the commandless Desktop session required to reach resume.'
        }
        $request.matchDeskRequirePrivacy = '1'
        Assert-PrivacyRefusal (Get-SmokeXml $paired $https 'resume' $request) 'resume'
        $stillRunning = (Get-SmokeXml $paired $https 'serverinfo' @{ uniqueid = $identity }).root.currentgame
        if ($stillRunning -ne $desktopId -or (Test-Path -LiteralPath $appMarker) -or
                [PairedAdmissionSmokeInterop]::Fingerprint() -cne $before) {
            throw 'A refused resume changed the existing session, started the marker app, or changed topology.'
        }
        if ($verifyIdentity) {
            # The synthetic client never starts RTSP. Allow that reservation to expire first.
            $request.Remove('matchDeskRequirePrivacy')
            $deadline = [DateTime]::UtcNow.AddSeconds(15)
            do {
                $ordinaryResume = Get-SmokeXml $paired $https 'resume' $request
                if ($ordinaryResume.root.status_message -cne 'Another streaming session is waiting to connect') { break }
                Start-Sleep -Milliseconds 250
            } while ([DateTime]::UtcNow -lt $deadline)
            if ($ordinaryResume.root.status_code -ne '200' -or $ordinaryResume.root.resume -ne '1' -or
                    $null -ne $ordinaryResume.root.MatchDeskPrivacyState) {
                throw "The authorized ordinary resume did not succeed: $($ordinaryResume.OuterXml)"
            }
            Write-SmokeSummary 'The request-identity candidate accepted ordinary launch and ordinary resume for the PIN-paired client.'
        }
        $null = Get-SmokeXml $paired $https 'cancel' @{ uniqueid = $identity }
        Write-SmokeSummary 'Ordinary commandless Desktop launch completed without privacy confirmation. Explicit protected resume was refused without changing the active session or display paths.'
    } else {
        if ($verifyIdentity) { throw "The request-identity candidate rejected ordinary launch: $($ordinary.OuterXml)" }
        Write-SmokeSummary "Ordinary Desktop launch returned $($ordinary.root.status_code) without privacy confirmation. Protected resume was not reached because the Desktop session did not start: $($ordinary.root.status_message)"
    }
    if ($verifyIdentity) {
        Assert-DisabledAndRevokedClient $server $clientTransport $webUi $https $adminName $adminPassword $request
    }
} finally {
    $exited = $true
    if ($process) {
        if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
        $exited = $process.WaitForExit(5000)
        $process.Dispose()
    }
    if ($exited) { Remove-NetFirewallRule -Name $firewall -ErrorAction SilentlyContinue }
    $plain.Dispose()
    $paired.Dispose()
    $clientTransport.Dispose()
    $client.Cert.Dispose()
    $client.Key.Dispose()
    $server.Cert.Dispose()
    $server.Key.Dispose()
}
if ([PairedAdmissionSmokeInterop]::Fingerprint() -cne $before) { throw 'The active display paths changed during loopback admission.' }
