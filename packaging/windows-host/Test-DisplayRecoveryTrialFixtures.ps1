$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Read-VerifiedX64Candidate.ps1')
. (Join-Path $PSScriptRoot 'Write-DisplayRecoveryTrialCandidate.ps1')

$scope = Join-Path ([IO.Path]::GetTempPath()) ("matchdesk-trial-fixture-{0}" -f [Guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($scope)
$source = Join-Path $scope 'input.exe'
$lockPath = Join-Path $scope 'console.lock'
$ownerPath = Join-Path $scope 'console.owner'
$rustDeskPath = Join-Path $scope 'MatchDesk.exe'
$recordPath = Join-Path $scope 'console.trial'
$rustManifestPath = Join-Path $scope 'rustdesk-candidate.json'
$sunManifestPath = Join-Path $scope 'sunshine-candidate.json'
$zipName = 'MatchDesk-Sunshine-Paired-Trial-x64.zip'
$zipPath = Join-Path $scope $zipName

try {
    $bytes = New-Object byte[] 512
    $bytes[0] = 0x4D
    $bytes[1] = 0x5A
    $bytes[0x3C] = 0x80
    $bytes[0x80] = 0x50
    $bytes[0x81] = 0x45
    $bytes[0x84] = 0x64
    $bytes[0x85] = 0x86
    $bytes[0x94] = 0xF0
    $bytes[0x96] = 0x02
    $bytes[0x98] = 0x0B
    $bytes[0x99] = 0x02
    [IO.File]::WriteAllBytes($source, $bytes)
    $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    $token = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    $admin = $token.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $stageArgs = @{ Scope = $scope; RustDeskPath = $source; RustDeskSha256 = $hash; UseAdministrativeOwner = $admin }

    $lock = [IO.File]::Open($lockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    try {
        try {
            Write-DisplayRecoveryTrialCandidate @stageArgs
            throw 'Staging unexpectedly entered the live lease.'
        } catch {
            if ($_.Exception.GetBaseException() -isnot [IO.IOException]) { throw }
        }
    } finally {
        $lock.Dispose()
    }
    [IO.File]::Delete($lockPath)

    [IO.File]::WriteAllText($ownerPath, "matchdesk-display-owner-v1`nsunshine`n")
    try {
        Write-DisplayRecoveryTrialCandidate @stageArgs
        throw 'Staging unexpectedly entered a pending recovery scope.'
    } catch {
        if ($_.Exception.Message -notlike '*already contains console.owner*') { throw }
    }
    [IO.File]::Delete($ownerPath)

    $stageArgs.RustDeskSha256 = '0' * 64
    try {
        Write-DisplayRecoveryTrialCandidate @stageArgs
        throw 'Staging accepted unverified candidate bytes.'
    } catch {
        if ($_.Exception.Message -notlike '*SHA-256 mismatch*') { throw }
    }
    if ([IO.File]::Exists($rustDeskPath) -or [IO.File]::Exists($recordPath) -or
            (Get-ChildItem -LiteralPath $scope -Filter '*.tmp')) {
        throw 'The failed staging left a partial candidate or an approval.'
    }

    $stageArgs.RustDeskSha256 = $hash
    $result = Write-DisplayRecoveryTrialCandidate @stageArgs
    $expected = "matchdesk-display-owner-v1-trial`n$($hash.ToLowerInvariant())`n"
    if ($result.image -ne $rustDeskPath -or $result.approval -ne $recordPath -or
            (Get-FileHash -LiteralPath $rustDeskPath -Algorithm SHA256).Hash -ne $hash -or
            [Convert]::ToBase64String([IO.File]::ReadAllBytes($recordPath)) -cne
                [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($expected))) {
        throw 'The staged trial bytes or approval format are incorrect.'
    }
    if ($admin) {
        foreach ($path in $lockPath, $rustDeskPath, $recordPath) {
            $owner = (Get-Acl -LiteralPath $path).GetOwner([Security.Principal.SecurityIdentifier]).Value
            if ($owner -ne 'S-1-5-32-544') { throw 'Trial file is missing its administrative owner.' }
        }
    }
    try {
        Write-DisplayRecoveryTrialCandidate @stageArgs
        throw 'A second staging unexpectedly replaced the approval.'
    } catch {
        if ($_.Exception.Message -notlike '*already contains MatchDesk.exe*') { throw }
    }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $sourceCommit = 'a' * 40
    $sharedManifest = [ordered]@{
        schemaVersion = 1
        ownerProtocol = 'matchdesk-display-owner-v1'
        architecture = 'x64'
        sourceCommit = $sourceCommit
    }
    $rustManifest = [ordered]@{} + $sharedManifest
    $rustManifest.candidateFile = 'MatchDesk.exe'
    $rustManifest.candidateSha256 = $hash
    $rustManifest.serviceName = 'RustDesk'
    $rustManifest | ConvertTo-Json | Set-Content -LiteralPath $rustManifestPath -Encoding utf8

    $sunManifest = [ordered]@{} + $sharedManifest
    $sunManifest.candidateFile = 'Sunshine/sunshine.exe'
    $sunManifest.candidateSha256 = $hash
    $sunManifest.serviceWrapperFile = 'Sunshine/tools/sunshinesvc.exe'
    $sunManifest.serviceWrapperSha256 = $hash
    $sunManifest.archiveFile = $zipName
    $package = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($member in $sunManifest.candidateFile, $sunManifest.serviceWrapperFile) {
            $stream = $package.CreateEntry($member).Open()
            try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
        }
    } finally {
        $package.Dispose()
    }
    $sunManifest.archiveSha256 = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
    $sunManifest | ConvertTo-Json | Set-Content -LiteralPath $sunManifestPath -Encoding utf8

    $pairVerifier = Join-Path $PSScriptRoot 'Test-DisplayRecoveryTrialArtifacts.ps1'
    $pairArgs = @{
        RustDeskArtifactDirectory = $scope
        SunshineArtifactDirectory = $scope
        ExpectedSourceCommit = $sourceCommit
    }
    $pair = & $pairVerifier @pairArgs | ConvertFrom-Json
    if ($pair.sourceCommit -ne $sourceCommit -or $pair.rustDeskSha256 -ne $hash -or
            $pair.sunshineEntry -cne $sunManifest.candidateFile -or $pair.interoperabilityVerified) {
        throw 'The pair manifest did not identify the matching candidate artifacts.'
    }

    $pairArgs.ExpectedSourceCommit = 'b' * 40
    try {
        & $pairVerifier @pairArgs
        throw 'A mismatched build source was accepted.'
    } catch {
        if ($_.Exception.Message -notlike '*does not match the expected source*') { throw }
    }

    $pairArgs.ExpectedSourceCommit = $sourceCommit
    $sunManifest.serviceWrapperSha256 = '0' * 64
    $sunManifest | ConvertTo-Json | Set-Content -LiteralPath $sunManifestPath -Encoding utf8
    try {
        & $pairVerifier @pairArgs
        throw 'An incorrect Sunshine member hash was accepted.'
    } catch {
        if ($_.Exception.Message -notlike '*Archive member SHA-256 mismatch*') { throw }
    }

} finally {
    foreach ($path in $source, $lockPath, $ownerPath, $rustDeskPath, $recordPath, $rustManifestPath, $sunManifestPath, $zipPath) {
        [IO.File]::Delete($path)
    }
    [IO.Directory]::Delete($scope)
}

Write-Host 'Display recovery trial staging fixtures passed.'
