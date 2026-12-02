[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RustDeskPath,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$RustDeskSha256,
    [Parameter(Mandatory)][string]$SunshinePath,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$SunshineSha256,
    [Parameter(Mandatory)][ValidateSet('matchdesk-display-owner-v1')][string]$DeclaredOwnerProtocol
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Read-VerifiedX64Candidate.ps1')

$rustDeskHash = Read-VerifiedX64Candidate -BinaryPath $RustDeskPath -ExpectedSha256 $RustDeskSha256 -Label 'RustDesk'
$sunshineHash = Read-VerifiedX64Candidate -BinaryPath $SunshinePath -ExpectedSha256 $SunshineSha256 -Label 'Sunshine'
if ($rustDeskHash -eq $sunshineHash) {
    throw 'The pair must contain distinct RustDesk and Sunshine executables.'
}

[pscustomobject]@{
    schemaVersion = 1
    architecture = 'x64'
    declaredOwnerProtocol = $DeclaredOwnerProtocol
    rustDeskSha256 = $rustDeskHash
    sunshineSha256 = $sunshineHash
    interoperabilityVerified = $false
    installationEligible = $false
} | ConvertTo-Json
