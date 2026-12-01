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
} finally {
    foreach ($path in $source, $lockPath, $ownerPath, $rustDeskPath, $recordPath) {
        [IO.File]::Delete($path)
    }
    [IO.Directory]::Delete($scope)
}

Write-Host 'Display recovery trial staging fixtures passed.'
