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
    $tailnetDir = Join-Path $PSScriptRoot '..\windows-tailnet'
    $previousArchitecture = $env:GOARCH
    Push-Location -LiteralPath $tailnetDir
    try {
        $env:GOARCH = 'amd64'
        & go build -trimpath -mod=readonly -o (Join-Path $staging 'MatchDeskTailnet.exe') .
        if ($LASTEXITCODE -ne 0) { throw "Tailnet component build failed ($LASTEXITCODE)." }
        $modules = & go list -mod=readonly -deps -f '{{with .Module}}{{.Path}}|{{.Dir}}{{end}}' .
        if ($LASTEXITCODE -ne 0) { throw 'Could not enumerate Tailnet dependencies.' }
        $goRoot = & go env GOROOT
        if ($LASTEXITCODE -ne 0) { throw 'Could not locate the Go runtime license.' }
        $notices = foreach ($entry in (@("Go|$goRoot") + $modules | Where-Object { $_ } | Sort-Object -Unique)) {
            $module, $directory = $entry -split '\|', 2
            if ($directory -eq (Get-Location).ProviderPath) { continue }
            foreach ($file in (Get-ChildItem -LiteralPath $directory -File |
                    Where-Object Name -Match '^(LICENSE|LICENCE|COPYING|NOTICE|PATENTS)([.-].+)?$' | Sort-Object Name)) {
                "$module / $($file.Name)"
                Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
                ''
            }
        }
        Set-Content -LiteralPath (Join-Path $staging 'MatchDeskTailnet-NOTICES.txt') -Value $notices -Encoding UTF8
    } finally {
        $env:GOARCH = $previousArchitecture
        Pop-Location
    }
    & $IsccPath "/DTailnetPayloadDir=$staging" "/O$staging" (Join-Path $PSScriptRoot 'WindowsHost.iss')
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
    $resolved = (Resolve-Path -LiteralPath $staging).ProviderPath
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
    if ($resolved.StartsWith($tempRoot + 'windows-host-build-', [StringComparison]::OrdinalIgnoreCase)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
