#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$CandidateDirectory,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$SourceCommit,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$SunshineCommit,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$DisplayDeviceCommit
)
$ErrorActionPreference = 'Stop'

function Assert-X64Executable([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    try {
        $reader = [IO.BinaryReader]::new($stream)
        if ($stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) {
            throw "Invalid executable header in $Path"
        }
        $stream.Position = 0x3C
        $offset = $reader.ReadInt32()
        if ($offset -lt 64 -or $offset -gt $stream.Length - 26) {
            throw "Invalid PE offset in $Path"
        }
        $stream.Position = $offset
        if ($reader.ReadUInt32() -ne 0x00004550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Expected x64 executable at $Path"
        }
        $stream.Position = $offset + 24
        if ($reader.ReadUInt16() -ne 0x020B) {
            throw "Expected PE32+ executable at $Path"
        }
    } finally {
        $stream.Dispose()
    }
}

$directory = (Resolve-Path -LiteralPath $CandidateDirectory).ProviderPath
$archiveName = 'MatchDesk-Sunshine-Paired-Trial-x64.zip'
$archive = Join-Path $directory $archiveName
$temporary = [IO.Directory]::CreateTempSubdirectory('matchdesk-sunshine-trial-').FullName
$packageRoot = Join-Path $temporary 'archive'
Expand-Archive -LiteralPath $archive -DestinationPath $packageRoot

$executables = @(Get-ChildItem -LiteralPath $packageRoot -Recurse -File -Filter 'sunshine.exe')
if ($executables.Count -ne 1) {
    throw "Expected exactly one sunshine.exe in the packaged candidate. Found $($executables.Count)."
}
$binary = $executables[0]
$wrapper = Join-Path $binary.Directory.FullName 'tools/sunshinesvc.exe'
Assert-X64Executable $binary.FullName
Assert-X64Executable $wrapper
foreach ($relative in @('zlib1.dll', 'assets/web/index.html', 'scripts/sunshine-setup.ps1')) {
    if (-not (Test-Path -LiteralPath (Join-Path $binary.Directory.FullName $relative) -PathType Leaf)) {
        throw "Required Sunshine package entry is missing ($relative)."
    }
}
$shaderPath = Join-Path $binary.Directory.FullName 'assets/shaders/directx'
if (-not (Get-ChildItem -LiteralPath $shaderPath -File | Select-Object -First 1)) {
    throw 'Required Windows display shader assets are missing.'
}

$serviceNames = @('SunshineService', 'SunshineSvc')
$before = @(Get-Service -Name $serviceNames -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { "$($_.Name),$($_.Status)" })
$stdout = Join-Path $temporary 'version.stdout'
$stderr = Join-Path $temporary 'version.stderr'
$previousPath = $env:PATH
try {
    # Exercise the archive with no library search path from the MSYS build environment.
    $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
    $process = Start-Process -FilePath $binary.FullName -ArgumentList '--version' -WorkingDirectory $binary.Directory.FullName `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr -WindowStyle Hidden -PassThru
    try {
        if (-not $process.WaitForExit(20000)) {
            $process.Kill()
            throw 'Packaged Sunshine did not complete the version command in 20 seconds.'
        }
        if ($process.ExitCode -ne 0) {
            throw "Packaged Sunshine version command failed ($($process.ExitCode))."
        }
    } finally {
        $process.Dispose()
    }
} finally {
    $env:PATH = $previousPath
}
$versionLog = @($stdout, $stderr, (Join-Path $binary.Directory.FullName 'config/sunshine.log')) |
    Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
    ForEach-Object { Get-Content -LiteralPath $_ -Raw }
if (($versionLog -join "`n") -notmatch "version:.*commit: $SunshineCommit\b") {
    throw 'Packaged Sunshine did not report the pinned upstream commit.'
}
$after = @(Get-Service -Name $serviceNames -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { "$($_.Name),$($_.Status)" })
if (($before -join '|') -cne ($after -join '|')) {
    throw 'The version smoke run changed the Sunshine service inventory.'
}

$relativeBinary = [IO.Path]::GetRelativePath($packageRoot, $binary.FullName).Replace('\', '/')
$relativeWrapper = [IO.Path]::GetRelativePath($packageRoot, $wrapper).Replace('\', '/')
$manifest = [ordered]@{
    schemaVersion = 1
    ownerProtocol = 'matchdesk-display-owner-v1'
    sourceCommit = $SourceCommit
    architecture = 'x64'
    candidateFile = $relativeBinary
    candidateSha256 = (Get-FileHash -LiteralPath $binary.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    archiveFile = $archiveName
    archiveSha256 = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    serviceWrapperFile = $relativeWrapper
    serviceWrapperSha256 = (Get-FileHash -LiteralPath $wrapper -Algorithm SHA256).Hash.ToLowerInvariant()
    upstream = [ordered]@{ sunshine = $SunshineCommit; libdisplaydevice = $DisplayDeviceCommit }
    startupSmoke = 'version-command'
}
$probe = Join-Path $directory 'matchdesk-display-probe.exe'
if (Test-Path -LiteralPath $probe -PathType Leaf) {
    Assert-X64Executable $probe
    $manifest['probeFile'] = 'matchdesk-display-probe.exe'
    $manifest['probeSha256'] = (Get-FileHash -LiteralPath $probe -Algorithm SHA256).Hash.ToLowerInvariant()
}
$manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $directory 'sunshine-candidate.json') -Encoding utf8NoBOM
Write-Host "Packaged Sunshine x64 version smoke passed at $relativeBinary."
