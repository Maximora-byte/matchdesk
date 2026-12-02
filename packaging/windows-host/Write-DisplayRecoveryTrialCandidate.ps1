function Set-DisplayRecoveryTrialAdministratorOwner {
    param([Parameter(Mandatory)][string]$Path)

    $sid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetOwner($sid)
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Write-DisplayRecoveryTrialCandidate {
    param(
        [Parameter(Mandatory)][string]$Scope,
        [Parameter(Mandatory)][string]$RustDeskPath,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$RustDeskSha256,
        [switch]$UseAdministrativeOwner
    )

    # The caller validates the protected directory before this function touches it.
    $lockPath = Join-Path $Scope 'console.lock'
    $lockItem = Get-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue
    if ($lockItem -and ($lockItem -isnot [IO.FileInfo] -or
            ($lockItem.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw 'The display recovery lock must be a regular file.'
    }
    if (-not $lockItem -and $UseAdministrativeOwner) {
        $lockTemp = Join-Path $Scope ("trial-lock-{0}.tmp" -f [Guid]::NewGuid())
        try {
            [IO.File]::Open($lockTemp, [IO.FileMode]::CreateNew,
                [IO.FileAccess]::ReadWrite, [IO.FileShare]::None).Dispose()
            Set-DisplayRecoveryTrialAdministratorOwner -Path $lockTemp
            [IO.File]::Move($lockTemp, $lockPath)
        } finally {
            [IO.File]::Delete($lockTemp)
        }
    }
    $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    $imageTemp = Join-Path $Scope ("trial-image-{0}.tmp" -f [Guid]::NewGuid())
    $recordTemp = Join-Path $Scope ("trial-record-{0}.tmp" -f [Guid]::NewGuid())
    $image = Join-Path $Scope 'MatchDesk.exe'
    $record = Join-Path $Scope 'console.trial'
    $installed = $false
    $approved = $false
    try {
        foreach ($name in 'MatchDesk.exe', 'console.trial', 'console.host', 'console.owner',
                'sunshine.state', 'rustdesk.state', 'rustdesk.private.state') {
            if (Get-Item -LiteralPath (Join-Path $Scope $name) -Force -ErrorAction SilentlyContinue) {
                throw "The protected scope already contains $name. Use a clean trial scope."
            }
        }

        $source = (Get-Item -LiteralPath $RustDeskPath).FullName
        $reader = [IO.File]::OpenRead($source)
        try {
            $writer = [IO.FileStream]::new($imageTemp, [IO.FileMode]::CreateNew,
                [IO.FileAccess]::Write, [IO.FileShare]::None)
            try {
                $reader.CopyTo($writer)
                $writer.Flush($true)
            } finally {
                $writer.Dispose()
            }
        } finally {
            $reader.Dispose()
        }

        $hash = Read-VerifiedX64Candidate -BinaryPath $imageTemp -ExpectedSha256 $RustDeskSha256 -Label 'RustDesk'
        if ($UseAdministrativeOwner) { Set-DisplayRecoveryTrialAdministratorOwner -Path $imageTemp }
        [IO.File]::Move($imageTemp, $image)
        $installed = $true

        $bytes = [Text.Encoding]::ASCII.GetBytes("matchdesk-display-owner-v1-trial`n$($hash.ToLowerInvariant())`n")
        $writer = [IO.FileStream]::new($recordTemp, [IO.FileMode]::CreateNew,
            [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $writer.Write($bytes, 0, $bytes.Length)
            $writer.Flush($true)
        } finally {
            $writer.Dispose()
        }
        if ($UseAdministrativeOwner) { Set-DisplayRecoveryTrialAdministratorOwner -Path $recordTemp }
        $candidate = Get-Item -LiteralPath $image
        $approval = Get-Item -LiteralPath $recordTemp
        if ($approval.LastWriteTimeUtc -lt $candidate.LastWriteTimeUtc -or
            $approval.LastWriteTimeUtc -lt $candidate.CreationTimeUtc) {
            throw 'The trial approval must be newer than the staged executable.'
        }
        [IO.File]::Move($recordTemp, $record)
        $approved = $true
        [pscustomobject]@{ image = $image; approval = $record; sha256 = $hash }
    } finally {
        try {
            [IO.File]::Delete($imageTemp)
            [IO.File]::Delete($recordTemp)
            if ($installed -and -not $approved) { [IO.File]::Delete($image) }
        } finally {
            $lock.Dispose()
        }
    }
}
