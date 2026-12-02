function Read-VerifiedX64Candidate {
    param(
        [Parameter(Mandatory)][string]$BinaryPath,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$ExpectedSha256,
        [Parameter(Mandatory)][string]$Label
    )

    $candidate = Get-Item -LiteralPath $BinaryPath
    if ($candidate -isnot [IO.FileInfo]) {
        throw "Specify the local $Label executable file."
    }

    $stream = [IO.File]::OpenRead($candidate.FullName)
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
        } finally {
            $sha.Dispose()
        }
        if ($hash -ine $ExpectedSha256) {
            throw "$Label candidate SHA-256 mismatch."
        }

        $stream.Position = 0
        $reader = [IO.BinaryReader]::new($stream)
        try {
            $invalidImage = "$Label candidate expected an x64 PE executable."
            if ($stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) { throw $invalidImage }
            $stream.Position = 0x3C
            $header = $reader.ReadInt32()
            if ($header -lt 64 -or $header -gt $stream.Length - 26) { throw $invalidImage }
            $stream.Position = $header
            if ($reader.ReadUInt32() -ne 0x00004550 -or $reader.ReadUInt16() -ne 0x8664) { throw $invalidImage }
            $stream.Position = $header + 20
            $optionalSize = $reader.ReadUInt16()
            $flags = $reader.ReadUInt16()
            if ($optionalSize -lt 2 -or $header + 24L + $optionalSize -gt $stream.Length -or
                ($flags -band 0x2002) -ne 0x0002 -or $reader.ReadUInt16() -ne 0x020B) {
                throw $invalidImage
            }
        } finally {
            $reader.Dispose()
        }
    } finally {
        $stream.Dispose()
    }

    $hash
}
