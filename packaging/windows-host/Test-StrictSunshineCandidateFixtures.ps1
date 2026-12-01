$ErrorActionPreference = 'Stop'
$checker = Join-Path $PSScriptRoot 'Test-StrictSunshineCandidate.ps1'
$fixture = [IO.Path]::GetTempFileName()
$secondFixture = [IO.Path]::GetTempFileName()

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
    [IO.File]::WriteAllBytes($fixture, $bytes)
    $hash = (Get-FileHash -LiteralPath $fixture -Algorithm SHA256).Hash
    $result = & $checker -BinaryPath $fixture -ExpectedSha256 $hash | ConvertFrom-Json
    if ($result.architecture -ne 'x64' -or $result.sha256 -ne $hash -or
        $result.strictPrivacyVerified -ne $false -or $result.installationEligible -ne $false) {
        throw 'Candidate preflight must verify identity and architecture only.'
    }

    try {
        & $checker -BinaryPath $fixture -ExpectedSha256 ('0' * 64)
        throw 'Mismatched hash unexpectedly passed.'
    } catch {
        if ($_.Exception.Message -notlike '*SHA-256 mismatch*') { throw }
    }

    $pairChecker = Join-Path $PSScriptRoot 'Test-DisplayRecoveryCandidatePair.ps1'
    $bytes[0x1FF] = 0xA5
    [IO.File]::WriteAllBytes($secondFixture, $bytes)
    $secondHash = (Get-FileHash -LiteralPath $secondFixture -Algorithm SHA256).Hash
    $pairArgs = @{
        RustDeskPath = $fixture
        RustDeskSha256 = $hash
        SunshinePath = $secondFixture
        SunshineSha256 = $secondHash
        DeclaredOwnerProtocol = 'matchdesk-display-owner-v1'
    }
    $pair = & $pairChecker @pairArgs | ConvertFrom-Json
    if ($pair.architecture -ne 'x64' -or $pair.declaredOwnerProtocol -ne 'matchdesk-display-owner-v1' -or
        $pair.rustDeskSha256 -ne $hash -or $pair.sunshineSha256 -ne $secondHash -or
        $pair.interoperabilityVerified -ne $false -or $pair.installationEligible -ne $false) {
        throw 'The pair preflight must report identities only.'
    }

    $pairArgs.RustDeskSha256 = '0' * 64
    try {
        & $pairChecker @pairArgs
        throw 'Mismatched RustDesk hash unexpectedly passed.'
    } catch {
        if ($_.Exception.Message -notlike '*RustDesk candidate SHA-256 mismatch*') { throw }
    }

    $pairArgs.RustDeskSha256 = $hash
    $pairArgs.SunshinePath = $fixture
    $pairArgs.SunshineSha256 = $hash
    try {
        & $pairChecker @pairArgs
        throw 'A duplicate candidate unexpectedly passed.'
    } catch {
        if ($_.Exception.Message -notlike '*distinct RustDesk and Sunshine executables*') { throw }
    }

    $bytes[0x84] = 0x4C
    $bytes[0x85] = 0x01
    [IO.File]::WriteAllBytes($fixture, $bytes)
    $hash = (Get-FileHash -LiteralPath $fixture -Algorithm SHA256).Hash
    try {
        & $checker -BinaryPath $fixture -ExpectedSha256 $hash
        throw 'Non-x64 PE unexpectedly passed.'
    } catch {
        if ($_.Exception.Message -notlike '*expected an x64 PE executable*') { throw }
    }
} finally {
    Remove-Item -LiteralPath $fixture, $secondFixture
}

Write-Host 'Strict Sunshine candidate fixtures passed.'
