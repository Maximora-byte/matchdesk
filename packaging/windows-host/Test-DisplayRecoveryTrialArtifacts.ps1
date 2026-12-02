#Requires -Version 5.1

[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RustDeskArtifactDirectory,
    [Parameter(Mandatory)][string]$SunshineArtifactDirectory,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{40}\z')][string]$ExpectedSourceCommit
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Read-VerifiedX64Candidate.ps1')
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Read-TrialManifest {
    param([string]$Directory, [string]$Name)

    $file = Join-Path $Directory $Name
    $manifest = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    if ($manifest.schemaVersion -ne 1 -or $manifest.ownerProtocol -cne 'matchdesk-display-owner-v1' -or
            $manifest.architecture -cne 'x64' -or $manifest.sourceCommit -ine $ExpectedSourceCommit) {
        throw "The trial artifact manifest does not match the expected source, protocol and architecture ($Name)."
    }
    $manifest
}

function Assert-ZipMemberHash {
    param($Zip, [string]$Name, [string]$ExpectedSha256)

    if ($ExpectedSha256 -notmatch '\A[0-9a-fA-F]{64}\z') {
        throw "Missing or invalid manifest SHA-256 for $Name."
    }
    $entries = @($Zip.Entries | Where-Object FullName -CEQ $Name)
    if ($entries.Count -ne 1) { throw "Expected exactly one archive member named $Name." }

    $stream = $entries[0].Open()
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
        } finally {
            $sha.Dispose()
        }
    } finally {
        $stream.Dispose()
    }
    if ($actual -ine $ExpectedSha256) { throw "Archive member SHA-256 mismatch for $Name." }
}

$rustRoot = (Resolve-Path -LiteralPath $RustDeskArtifactDirectory).ProviderPath
$sunRoot = (Resolve-Path -LiteralPath $SunshineArtifactDirectory).ProviderPath
$rust = Read-TrialManifest -Directory $rustRoot -Name 'rustdesk-candidate.json'
$sun = Read-TrialManifest -Directory $sunRoot -Name 'sunshine-candidate.json'
if ($rust.candidateFile -cne 'MatchDesk.exe' -or $rust.serviceName -cnotin @('RustDesk', 'MatchDesk')) {
    throw 'Unexpected RustDesk trial executable or service name.'
}

$rustPath = Join-Path $rustRoot 'MatchDesk.exe'
$rustHash = Read-VerifiedX64Candidate -BinaryPath $rustPath -ExpectedSha256 $rust.candidateSha256 -Label 'RustDesk'
if ($sun.archiveFile -cne 'MatchDesk-Sunshine-Paired-Trial-x64.zip' -or
        $sun.archiveSha256 -notmatch '\A[0-9a-fA-F]{64}\z' -or
        $sun.candidateFile -notmatch '\A(?:[A-Za-z0-9_. -]+/)*sunshine\.exe\z' -or
        $sun.candidateFile -match '(^|/)\.\.?(/|$)') {
    throw 'Unexpected Sunshine trial archive manifest.'
}
$memberDirectory = $sun.candidateFile.Substring(0, $sun.candidateFile.LastIndexOf('/') + 1)
if ($sun.serviceWrapperFile -cne ($memberDirectory + 'tools/sunshinesvc.exe')) {
    throw 'The Sunshine service wrapper must appear next to the candidate in the tools directory.'
}
$sunPath = Join-Path $sunRoot $sun.archiveFile
if ((Get-FileHash -LiteralPath $sunPath -Algorithm SHA256).Hash -ine $sun.archiveSha256) {
    throw 'Sunshine trial archive SHA-256 mismatch.'
}

$zip = [IO.Compression.ZipFile]::OpenRead($sunPath)
try {
    Assert-ZipMemberHash -Zip $zip -Name $sun.candidateFile -ExpectedSha256 $sun.candidateSha256
    Assert-ZipMemberHash -Zip $zip -Name $sun.serviceWrapperFile -ExpectedSha256 $sun.serviceWrapperSha256
} finally {
    $zip.Dispose()
}

[pscustomobject]@{
    sourceCommit = $rust.sourceCommit
    ownerProtocol = $rust.ownerProtocol
    serviceName = $rust.serviceName
    rustDeskPath = $rustPath
    rustDeskSha256 = $rustHash
    sunshineArchive = $sunPath
    sunshineArchiveSha256 = $sun.archiveSha256
    sunshineEntry = $sun.candidateFile
    sunshineSha256 = $sun.candidateSha256
    interoperabilityVerified = $false
} | ConvertTo-Json
