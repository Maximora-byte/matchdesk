[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BinaryPath,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$ExpectedSha256
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Read-VerifiedX64Candidate.ps1')
$hash = Read-VerifiedX64Candidate -BinaryPath $BinaryPath -ExpectedSha256 $ExpectedSha256 -Label 'Strict Sunshine'

[pscustomobject]@{
    schemaVersion = 1
    architecture = 'x64'
    sha256 = $hash
    strictPrivacyVerified = $false
    installationEligible = $false
} | ConvertTo-Json -Compress
