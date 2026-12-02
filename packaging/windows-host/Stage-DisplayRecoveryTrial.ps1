#Requires -Version 5.1
#Requires -RunAsAdministrator

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$RustDeskPath,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$RustDeskSha256,
    [Parameter(Mandatory)][string]$SunshinePath,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$SunshineSha256,
    [ValidateSet('RustDesk', 'MatchDesk')][string]$ServiceName = 'RustDesk'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Read-VerifiedX64Candidate.ps1')
. (Join-Path $PSScriptRoot 'Write-DisplayRecoveryTrialCandidate.ps1')

$programData = [Environment]::GetFolderPath('CommonApplicationData')
if (-not $programData -or
        ((Get-Item -LiteralPath $programData -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Display recovery trial staging requires a local ProgramData directory.'
}
$scope = Join-Path $programData 'MatchDeskDisplayRecovery'
$item = Get-Item -LiteralPath $scope -Force
if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'The trial scope must be a protected directory without filesystem links.'
}
$acl = Get-Acl -LiteralPath $scope
$sidType = [Security.Principal.SecurityIdentifier]
$administrators = 'S-1-5-32-544'
$system = 'S-1-5-18'
$trusted = @($administrators, $system)
$owner = $acl.GetOwner($sidType).Value
$entries = @($acl.GetAccessRules($true, $false, $sidType))
if (-not $acl.AreAccessRulesProtected -or $owner -notin $trusted -or $entries.Count -ne 2) {
    throw 'The trial scope must use the ACL from Initialize-DisplayRecoveryScope.ps1.'
}
$inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
foreach ($sid in $trusted) {
    $rule = $entries | Where-Object { $_.IdentityReference.Value -eq $sid }
    if (-not $rule -or $rule.AccessControlType -ne 'Allow' -or
            $rule.FileSystemRights -ne 'FullControl' -or $rule.InheritanceFlags -ne $inherit -or
            $rule.PropagationFlags -ne 'None') {
        throw 'The trial scope must give inherited full access only to SYSTEM and Administrators.'
    }
}
if (Get-Service -Name MatchDesk,RustDesk -ErrorAction SilentlyContinue) {
    throw 'Stage the candidate on a test host before registering its MatchDesk or RustDesk service.'
}

$pair = & (Join-Path $PSScriptRoot 'Test-DisplayRecoveryCandidatePair.ps1') `
    -RustDeskPath $RustDeskPath -RustDeskSha256 $RustDeskSha256 `
    -SunshinePath $SunshinePath -SunshineSha256 $SunshineSha256 `
    -DeclaredOwnerProtocol matchdesk-display-owner-v1 | ConvertFrom-Json
if ($PSCmdlet.ShouldProcess($scope, 'Stage the approved MatchDesk trial binary and owner approval')) {
    $staged = Write-DisplayRecoveryTrialCandidate -Scope $scope -RustDeskPath $RustDeskPath `
        -RustDeskSha256 $pair.rustDeskSha256 -UseAdministrativeOwner
    [pscustomobject]@{
        ownerProtocol = $pair.declaredOwnerProtocol
        serviceName = $ServiceName
        candidatePath = $staged.image
        approvalPath = $staged.approval
        rustDeskSha256 = $staged.sha256
        sunshineSha256 = $pair.sunshineSha256
        serviceImageCommand = '"{0}" --service' -f $staged.image
    } | ConvertTo-Json
}
