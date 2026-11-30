#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$OutputDirectory = (Join-Path $PSScriptRoot '..\..\dist\windows-host'),
    [string]$IsccPath
)

$ErrorActionPreference = 'Stop'

if (-not $IsccPath) {
    $compiler = Get-Command ISCC.exe -CommandType Application -ErrorAction SilentlyContinue
    if ($compiler) {
        $IsccPath = $compiler.Source
    } else {
        $IsccPath = Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'
    }
}
if (-not (Test-Path -LiteralPath $IsccPath -PathType Leaf)) {
    throw 'Install Inno Setup 6.4.3 or supply the path to ISCC.exe with -IsccPath.'
}
$IsccPath = (Resolve-Path -LiteralPath $IsccPath).ProviderPath

$staging = Join-Path ([IO.Path]::GetTempPath()) ('windows-host-build-' + [Guid]::NewGuid())
$outputName = 'MatchDesk-Host-x64-Setup.exe'
New-Item -ItemType Directory -Path $staging | Out-Null
try {
    & $IsccPath "/O$staging" (Join-Path $PSScriptRoot 'WindowsHost.iss')
    if ($LASTEXITCODE -ne 0) {
        throw "Inno Setup compilation failed with exit code $LASTEXITCODE."
    }

    $outputFile = Join-Path $staging $outputName
    $outputHash = (Get-FileHash -LiteralPath $outputFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
    New-Item -ItemType Directory -Path $outputPath -Force | Out-Null
    Copy-Item -LiteralPath $outputFile -Destination $outputPath -Force
    Set-Content -LiteralPath (Join-Path $outputPath "$outputName.sha256") -Encoding Ascii -Value "$outputHash  $outputName"
    Write-Host "Installer: $(Join-Path $outputPath $outputName)"
} finally {
    Remove-Item -LiteralPath $staging -Recurse -Force
}
