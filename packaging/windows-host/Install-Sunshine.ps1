#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory, ParameterSetName = 'Install')][string]$ArchivePath,
    [Parameter(Mandatory)][string]$InstallRoot,
    [Parameter(Mandatory, ParameterSetName = 'Probe')][switch]$Probe,
    [Parameter(Mandatory, ParameterSetName = 'Uninstall')][switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    $env:PSModulePath = Join-Path $PSHOME 'Modules'
}
$serviceName = 'SunshineService'
$pinnedHash = '233008E46F4C0E501A586CBFD6C4FD4A4C0D414A0B5FC7F13C070EB92EC3824B'
$markerName = '.matchall-sunshine-sha256'
$adminSid = 'S-1-5-32-544'
$systemSid = 'S-1-5-18'
$ruleNames = @{
    TCP = 'MatchAll.Sunshine.Tailnet.TCP'
    UDP = 'MatchAll.Sunshine.Tailnet.UDP'
    Web = 'MatchAll.Sunshine.Web.RemoteBlock'
}

function Assert-ProtectedDirectory([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    if (-not $item.PSIsContainer -or $item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Sunshine requires a regular directory at '$Path'."
    }
    $security = Get-Acl -LiteralPath $Path
    $identityType = [Security.Principal.SecurityIdentifier]
    $trusted = @(
        $adminSid, $systemSid, [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
        'S-1-3-0', # CREATOR OWNER, used by Program Files inheritance
        'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464' # TrustedInstaller
    )
    $writeRights = [Security.AccessControl.FileSystemRights](
        'Write,Delete,DeleteSubdirectoriesAndFiles,ChangePermissions,TakeOwnership'
    )
    if ($security.GetOwner($identityType).Value -notin $trusted) {
        throw "Sunshine installation directory '$Path' has an untrusted owner."
    }
    foreach ($ace in $security.GetAccessRules($true, $true, $identityType)) {
        if ($ace.AccessControlType -eq 'Allow' -and $ace.IdentityReference.Value -notin $trusted -and
            ([int]$ace.FileSystemRights -band ([int]$writeRights -bor 0x50000000))) {
            throw "Sunshine installation directory '$Path' is writable by an untrusted principal."
        }
    }
}

function Set-ManagedDirectoryAcl([string]$Path, [switch]$Private) {
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $readerAce = if ($Private) { '' } else { '(A;OICI;GRGX;;;BU)' }
    $acl.SetSecurityDescriptorSddlForm("O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)$readerAce")
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Export-ManagedSunshineCertificate {
    param([string]$ConfigRoot, [string]$Destination)
    $credentials = Join-Path $ConfigRoot 'credentials'
    $source = Join-Path $credentials 'cacert.pem'
    $staged = Join-Path (Split-Path -Parent $Destination) ('.sunshine-cert-' + [Guid]::NewGuid().ToString('N'))
    try {
        if (Test-Path -LiteralPath $Destination -PathType Leaf) {
            [IO.File]::Delete($Destination)
        }
        # A customized certificate can live outside the managed private configuration.
        if (Select-String -LiteralPath (Join-Path $ConfigRoot 'sunshine.conf') -Pattern '^[ \t]*cert[ \t]*=' -Quiet) {
            Write-Warning 'Sunshine uses a custom certificate. Use its local web UI for pairing.'
            return
        }
        # The service supervisor reports Running before Sunshine starts and probes its encoders.
        for ($attempt = 0; $attempt -lt 60 -and !(Test-Path -LiteralPath $source -PathType Leaf); $attempt++) {
            Start-Sleep -Seconds 1
        }
        if (!(Test-Path -LiteralPath $source -PathType Leaf)) {
            throw 'Sunshine did not create its default certificate within 60 seconds.'
        }
        Assert-ProtectedDirectory $credentials
        $certificateFile = Get-Item -LiteralPath $source -Force
        if (($certificateFile.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $certificateFile.Length -gt 16384) {
            throw 'Sunshine did not create a regular public certificate.'
        }
        $pem = [IO.File]::ReadAllBytes($source)
        if ([Text.Encoding]::ASCII.GetString($pem).Trim() -notmatch '^-----BEGIN CERTIFICATE-----\r?\n([A-Za-z0-9+/=\r\n]+)\r?\n-----END CERTIFICATE-----$') {
            throw 'Expected one public X.509 certificate.'
        }
        $der = [Convert]::FromBase64String($Matches[1])
        $certificate = [Security.Cryptography.X509Certificates.X509Certificate2]::new($der)
        try {
            if ($certificate.HasPrivateKey -or
                [Convert]::ToBase64String($certificate.RawData) -cne [Convert]::ToBase64String($der)) {
                throw 'Expected only the public Sunshine certificate.'
            }
        } finally {
            $certificate.Dispose()
        }
        [IO.File]::WriteAllBytes($staged, $pem)
        $acl = Get-Acl -LiteralPath $staged
        $acl.SetSecurityDescriptorSddlForm('D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;GR;;;BU)', [Security.AccessControl.AccessControlSections]::Access)
        Set-Acl -LiteralPath $staged -AclObject $acl
        [IO.File]::Move($staged, $Destination)
    } catch {
        Write-Warning "The Sunshine public certificate could not be exported. $($_.Exception.Message)"
    } finally {
        if (Test-Path -LiteralPath $staged -PathType Leaf -ErrorAction SilentlyContinue) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-ServiceControl {
    & (Join-Path $env:SystemRoot 'System32\sc.exe') @args | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Windows service control failed with exit code $LASTEXITCODE." }
}

function Stop-ManagedService {
    $controller = Get-Service -Name $serviceName
    if ($controller.Status -ne 'Stopped') {
        Stop-Service -InputObject $controller
        $controller.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30))
    }
}

function Get-OwnedFirewallRule([string]$Name) {
    $rule = Get-NetFirewallRule -PolicyStore PersistentStore -Name $Name -ErrorAction SilentlyContinue
    if ($rule) {
        $application = $rule | Get-NetFirewallApplicationFilter
        if ($application.Program -ine $sunshineExe) {
            throw "Firewall rule '$Name' belongs to another application."
        }
        $rule
    }
}

function Set-ManagedFirewallRule([string]$Name, [hashtable]$Scope) {
    $rule = Get-OwnedFirewallRule $Name
    if ($rule) {
        $update = $Scope.Clone()
        $update.NewDisplayName = $update.DisplayName
        $update.Remove('DisplayName')
        Set-NetFirewallRule -InputObject $rule @update
    } else {
        New-NetFirewallRule -PolicyStore PersistentStore -Name $Name @Scope | Out-Null
    }
}

function Remove-ManagedFirewallRule([string]$Name) {
    $rule = Get-OwnedFirewallRule $Name
    if ($rule) { Remove-NetFirewallRule -InputObject $rule }
}

function Set-ManagedFirewall {
    $common = @{
        Program = $sunshineExe
        Direction = 'Inbound'
        Profile = 'Any'
        Enabled = 'True'
        EdgeTraversalPolicy = 'Block'
    }
    $admin = $common.Clone()
    $admin.DisplayName = 'MatchAll Sunshine block remote administration'
    $admin.Action = 'Block'
    $admin.Protocol = 'TCP'
    $admin.LocalPort = '47990'
    $admin.RemoteAddress = @(
        '0.0.0.0-126.255.255.255', '128.0.0.0-255.255.255.255',
        '::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff'
    )
    Set-ManagedFirewallRule $ruleNames.Web $admin

    # The Tailscale service creates its tunnel adapter before user authentication.
    $deadline = [DateTime]::UtcNow.AddSeconds(25)
    do {
        $adapters = @(Get-NetAdapter -IncludeHidden | Where-Object {
            $_.InterfaceDescription -match '^Tailscale Tunnel(?: #\d+)?$' -and
            $_.Status -notin @('Disabled', 'Not Present')
        })
        if ($adapters.Count -eq 1) { break }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)
    if ($adapters.Count -ne 1) {
        foreach ($name in @($ruleNames.TCP, $ruleNames.UDP)) {
            Remove-ManagedFirewallRule $name
        }
        Write-Warning 'Tailscale tunnel adapter is unavailable or ambiguous. Sunshine streaming firewall access remains closed. Rerun setup when the adapter is visible.'
        return
    }

    $stream = $common.Clone()
    $stream.InterfaceAlias = [WildcardPattern]::Escape($adapters[0].Name)
    $stream.LocalAddress = '100.64.0.0/10'
    $stream.RemoteAddress = '100.64.0.0/10'
    $stream.Action = 'Allow'
    $stream.Protocol = 'TCP'
    $stream.DisplayName = 'MatchAll Sunshine Tailscale TCP'
    $stream.LocalPort = @('47984', '47989', '48010')
    Set-ManagedFirewallRule $ruleNames.TCP $stream
    $stream.Protocol = 'UDP'
    $stream.DisplayName = 'MatchAll Sunshine Tailscale UDP'
    $stream.LocalPort = @('47998', '47999', '48000', '48002')
    Set-ManagedFirewallRule $ruleNames.UDP $stream
}

$programFiles = [Environment]::GetFolderPath('ProgramFiles').TrimEnd('\')
$InstallRoot = [IO.Path]::GetFullPath($InstallRoot).TrimEnd('\')
if (-not $programFiles -or -not $InstallRoot.StartsWith("$programFiles\", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The managed Sunshine service must be installed under Program Files.'
}
$installParent = Split-Path -Parent $InstallRoot
$publicCert = Join-Path $installParent 'sunshine-local-cert.pem'
$serviceExe = Join-Path $InstallRoot 'tools\sunshinesvc.exe'
$sunshineExe = Join-Path $InstallRoot 'sunshine.exe'
$marker = Join-Path $InstallRoot $markerName
$serviceImage = '"' + $serviceExe + '"'
$services = @(Get-CimInstance -ClassName Win32_Service -Filter "Name = 'SunshineService' OR Name = 'SunshineSvc'")
$service = $services | Where-Object Name -eq $serviceName
if (($service -and ($service.PathName -ine $serviceImage -or -not (Test-Path -LiteralPath $marker -PathType Leaf))) -or
    (-not $service -and $services)) {
    return 'Preserved'
}

if ($Uninstall -and -not (Test-Path -LiteralPath $marker -PathType Leaf)) { return 'Absent' }

$path = $InstallRoot
while ($path.Length -ge $programFiles.Length) {
    if (Test-Path -LiteralPath $path) { Assert-ProtectedDirectory $path }
    if ($path -ieq $programFiles) { break }
    $path = Split-Path -Parent $path
}
if (Test-Path -LiteralPath $InstallRoot) {
    if (-not (Test-Path -LiteralPath $marker -PathType Leaf) -or
        (Get-Item -LiteralPath $marker -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "The Sunshine directory '$InstallRoot' already exists outside bundle management."
    }
    Assert-ProtectedDirectory (Join-Path $InstallRoot 'config')
    Assert-ProtectedDirectory (Join-Path $InstallRoot 'tools')
}

if ($Uninstall) {
    if ($service) {
        Stop-ManagedService
        Invoke-ServiceControl delete $serviceName
    }
    foreach ($name in $ruleNames.Values) {
        Remove-ManagedFirewallRule $name
    }
    if (Test-Path -LiteralPath $publicCert -PathType Leaf) {
        [IO.File]::Delete($publicCert)
    }
    return 'Removed'
}

if (-not $service) {
    $running = Get-CimInstance -ClassName Win32_Process -Filter "Name = 'sunshine.exe'"
    if ($running) { throw 'An existing Sunshine process is active. Close it before installing the managed service.' }
}

$hadPayload = Test-Path -LiteralPath $marker -PathType Leaf
$samePayload = $hadPayload -and (Get-Content -LiteralPath $marker -Raw).Trim() -eq $pinnedHash -and
    (Test-Path -LiteralPath $serviceExe -PathType Leaf) -and (Test-Path -LiteralPath $sunshineExe -PathType Leaf)
if ($Probe) {
    if ($samePayload) { return 'Ready' }
    return 'NeedsArchive'
}
if (-not $samePayload -and (Get-FileHash -LiteralPath $ArchivePath -Algorithm SHA256).Hash -ne $pinnedHash) {
    throw 'Unexpected Sunshine archive SHA-256. Use the pinned Sunshine AMD64 lite archive.'
}
$changed = $false
$backupMoved = $false
$installSucceeded = $false
$serviceCreated = $false
$restartOldService = $false
$stage = $null
$backup = $null

try {
    if (-not $samePayload) {
        [IO.Directory]::CreateDirectory($installParent) | Out-Null
        $stage = Join-Path $installParent ('.sunshine-stage-' + [Guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($stage) | Out-Null
        Set-ManagedDirectoryAcl $stage
        $stagedArchive = Join-Path $stage 'sunshine.zip'
        Copy-Item -LiteralPath $ArchivePath -Destination $stagedArchive
        if ((Get-FileHash -LiteralPath $stagedArchive -Algorithm SHA256).Hash -ne $pinnedHash) {
            throw 'Unexpected Sunshine archive SHA-256 after copying to the protected staging directory.'
        }
        Expand-Archive -LiteralPath $stagedArchive -DestinationPath $stage
        $payload = Join-Path $stage 'Sunshine'
        foreach ($file in @('sunshine.exe', 'tools\sunshinesvc.exe')) {
            if (-not (Test-Path -LiteralPath (Join-Path $payload $file) -PathType Leaf)) {
                throw "Sunshine archive is missing '$file'."
            }
        }
        Set-ManagedDirectoryAcl $payload
        $config = Join-Path $payload 'config'
        [IO.Directory]::CreateDirectory($config) | Out-Null
        Set-ManagedDirectoryAcl $config -Private
        if ($service) {
            $restartOldService = $service.State -eq 'Running'
            Stop-ManagedService
        }
        if ($hadPayload) {
            $previousConfig = Join-Path $InstallRoot 'config'
            Get-ChildItem -LiteralPath $previousConfig -Force | ForEach-Object {
                Copy-Item -LiteralPath $_.FullName -Destination $config -Recurse -Force
            }
        } else {
            # Windows Sunshine resolves configuration and credentials relative to its executable.
            Set-Content -LiteralPath (Join-Path $config 'sunshine.conf') -Encoding Ascii -Value @(
                'origin_web_ui_allowed = pc', 'upnp = disabled'
            )
        }
        Set-Content -LiteralPath (Join-Path $payload $markerName) -Encoding Ascii -Value $pinnedHash
        if ($hadPayload) {
            $backup = Join-Path $stage 'previous'
            [IO.Directory]::Move($InstallRoot, $backup)
            $backupMoved = $true
        }
        [IO.Directory]::Move($payload, $InstallRoot)
        $changed = $true
    }

    Set-ManagedFirewall
    if ($service) {
        Set-Service -Name $serviceName -StartupType Automatic
    } else {
        New-Service -Name $serviceName -BinaryPathName $serviceImage -StartupType Automatic `
            -DisplayName 'Sunshine Service' -Description 'Sunshine is a self-hosted game stream host for Moonlight.' | Out-Null
        $serviceCreated = $true
    }
    Invoke-ServiceControl failure $serviceName 'reset=' 86400 'actions=' 'restart/5000/restart/15000/restart/60000'
    $controller = Get-Service -Name $serviceName
    if ($controller.Status -ne 'Running') {
        Start-Service -InputObject $controller
        $controller.WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
    }
    $installSucceeded = $true
} catch {
    if ($serviceCreated) {
        Stop-ManagedService
        Invoke-ServiceControl delete $serviceName
    } elseif ($changed -and $service) {
        Stop-ManagedService
    }
    if ($changed) {
        [IO.Directory]::Move($InstallRoot, (Join-Path $stage 'failed'))
    }
    if ($backupMoved) {
        [IO.Directory]::Move($backup, $InstallRoot)
        $backupMoved = $false
    }
    if ($restartOldService) {
        Start-Service -Name $serviceName
    }
    if (-not $hadPayload) {
        foreach ($name in $ruleNames.Values) {
            Remove-ManagedFirewallRule $name
        }
    }
    throw
} finally {
    if ($backupMoved -and -not $installSucceeded) {
        Write-Warning "The previous Sunshine installation is retained at '$backup'."
    } elseif ($stage -and (Test-Path -LiteralPath $stage)) {
        try {
            [IO.Directory]::Delete($stage, $true)
        } catch {
            Write-Warning "Sunshine staging cleanup failed at '$stage'. $($_.Exception.Message)"
        }
    }
}

Export-ManagedSunshineCertificate -ConfigRoot (Join-Path $InstallRoot 'config') -Destination $publicCert
if (-not $hadPayload) { return 'Installed' }
if ($changed) { return 'Updated' }
return 'Ready'
