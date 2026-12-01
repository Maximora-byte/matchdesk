#Requires -Version 5.1
#Requires -RunAsAdministrator

[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'
$programData = [Environment]::GetFolderPath('CommonApplicationData')
if (-not $programData -or ((Get-Item -LiteralPath $programData -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Managed display ownership requires a local ProgramData directory.'
}

$scope = Join-Path $programData 'MatchDeskDisplayRecovery'
if (Test-Path -LiteralPath $scope) {
    $item = Get-Item -LiteralPath $scope -Force
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The display recovery scope must be a directory without filesystem links.'
    }
    Write-Output 'The recovery scope exists. Sunshine checks its ACL before use.'
    return
}

$administrators = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$security = [Security.AccessControl.DirectorySecurity]::new()
$security.SetOwner($administrators)
$security.SetAccessRuleProtection($true, $false)
$inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
foreach ($sid in @($administrators, $system)) {
    $rule = [Security.AccessControl.FileSystemAccessRule]::new(
        $sid, [Security.AccessControl.FileSystemRights]::FullControl, $inherit,
        [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow
    )
    $security.AddAccessRule($rule)
}

if ($PSCmdlet.ShouldProcess($scope, 'Create LocalSystem display recovery scope')) {
    [void][IO.Directory]::CreateDirectory($scope, $security)
    Write-Output 'The display recovery scope was created.'
}
