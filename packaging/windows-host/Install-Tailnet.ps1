#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Install')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Install')][string]$Executable,
    [Parameter(Mandatory, ParameterSetName = 'Uninstall')][switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    $env:PSModulePath = Join-Path $PSHOME 'Modules'
}
$serviceName = 'MatchDeskTailnet'
$root = Join-Path $env:ProgramFiles 'RustDesk Windows Host'
$installed = Join-Path $root 'MatchDeskTailnet.exe'
$serviceImage = '"{0}" --service' -f $installed
$state = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'MatchDeskTailnet'

function Invoke-ServiceControl {
    & (Join-Path $env:SystemRoot 'System32\sc.exe') @args | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Tailnet service control failed ($LASTEXITCODE)." }
}

function Stop-TailnetService {
    $controller = Get-Service -Name $serviceName
    try {
        if ($controller.Status -ne 'Stopped') {
            Stop-Service -InputObject $controller -NoWait
            $controller.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30))
        }
    } finally {
        $controller.Dispose()
    }
}

function Start-TailnetService {
    $controller = Get-Service -Name $serviceName
    try {
        Start-Service -InputObject $controller
        $controller.WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
    } finally {
        $controller.Dispose()
    }
}

function Initialize-TailnetState {
    $identityType = [Security.Principal.SecurityIdentifier]
    $trusted = 'S-1-5-18', 'S-1-5-32-544'
    $privateAcl = [Security.AccessControl.DirectorySecurity]::new()
    $privateAcl.SetSecurityDescriptorSddlForm('O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
    # Apply the ACL at creation, before a privileged service can use the path.
    [void][IO.Directory]::CreateDirectory($state, $privateAcl)
    $directory = Get-Item -LiteralPath $state -Force
    if (-not $directory.PSIsContainer -or $directory.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'The Tailnet state location must be a regular directory.'
    }
    $acl = Get-Acl -LiteralPath $state
    if (-not $acl.AreAccessRulesProtected -or $acl.GetOwner($identityType).Value -notin $trusted) {
        throw 'The Tailnet state directory has an unexpected owner or inherits permissions.'
    }
    foreach ($rule in $acl.GetAccessRules($true, $true, $identityType)) {
        if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin $trusted) {
            throw 'The Tailnet state directory grants access to an unexpected account.'
        }
    }
}

$rootItem = Get-Item -LiteralPath $root -Force
if (-not $rootItem.PSIsContainer -or $rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'The MatchDesk Host install location must be a regular directory.'
}
$sid = [Security.Principal.SecurityIdentifier]
$trustedOwners = @(
    'S-1-5-18', 'S-1-5-32-544', 'S-1-3-0',
    'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464',
    [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
)
$rootAcl = Get-Acl -LiteralPath $root
$writeRights = [Security.AccessControl.FileSystemRights]('Write,Delete,DeleteSubdirectoriesAndFiles,ChangePermissions,TakeOwnership')
if ($rootAcl.GetOwner($sid).Value -notin $trustedOwners -or @($rootAcl.GetAccessRules($true, $true, $sid) |
    Where-Object { $_.AccessControlType -eq 'Allow' -and $_.IdentityReference.Value -notin $trustedOwners -and
        ([int]$_.FileSystemRights -band ([int]$writeRights -bor 0x50000000)) }).Count) {
    throw 'The MatchDesk Host install location can be modified by an unexpected account.'
}
$registered = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$serviceName" -ErrorAction SilentlyContinue
if ($registered -and ($registered.ImagePath -ine $serviceImage -or $registered.ObjectName -ine 'LocalSystem')) {
    throw 'The existing MatchDeskTailnet service belongs to a different installation.'
}

if ($Uninstall) {
    if ($registered) {
        Stop-TailnetService
        Invoke-ServiceControl delete $serviceName
    }
    if (Test-Path -LiteralPath $installed -PathType Leaf) { Remove-Item -LiteralPath $installed -Force }
    return
}

Initialize-TailnetState
$pending = Join-Path $root ("tailnet-{0}.new" -f [Guid]::NewGuid())
$backup = "$pending.bak"
$created = $false
$replaced = $false
try {
    Copy-Item -LiteralPath $Executable -Destination $pending
    if ($registered) {
        $wasRunning = (Get-Service -Name $serviceName).Status -eq 'Running'
        Stop-TailnetService
    }
    if (Test-Path -LiteralPath $installed -PathType Leaf) {
        [IO.File]::Replace($pending, $installed, $backup)
    } else {
        [IO.File]::Move($pending, $installed)
    }
    $replaced = $true
    if (-not $registered) {
        $controller = New-Service -Name $serviceName -BinaryPathName $serviceImage -StartupType Automatic `
            -DisplayName 'MatchDesk Tailnet' -Description 'Connects the MatchDesk streaming host to its Tailnet.'
        $created = $true
        $controller.Dispose()
    } elseif ($registered.Start -ne 2) {
        Set-Service -Name $serviceName -StartupType Automatic
    }
    Invoke-ServiceControl failure $serviceName 'reset=' '86400' 'actions=' 'restart/5000/restart/15000/restart/60000'
    Invoke-ServiceControl failureflag $serviceName 1
    Start-TailnetService
} catch {
    $installFailure = $_
    try {
        if ($created -or $registered) { Stop-TailnetService }
        if ($created) { Invoke-ServiceControl delete $serviceName }
        if (Test-Path -LiteralPath $backup -PathType Leaf) {
            [IO.File]::Replace($backup, $installed, $null)
        } elseif ($replaced) {
            Remove-Item -LiteralPath $installed -Force
        }
        if ($registered) {
            if ($wasRunning) { Start-TailnetService }
            if ($registered.Start -eq 3) { Set-Service -Name $serviceName -StartupType Manual }
            if ($registered.Start -eq 4) { Set-Service -Name $serviceName -StartupType Disabled }
        }
    } catch {
        throw "Tailnet installation failed: $installFailure. Recovery failed: $_"
    }
    throw $installFailure
} finally {
    if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending -Force }
}
if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Force }
