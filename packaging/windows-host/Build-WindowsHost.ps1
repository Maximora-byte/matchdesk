#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$OutputDirectory,
    [string]$IsccPath,
    [string]$SunshineArchive,
    [string]$AppDirectory,
    [string]$AppOutputDirectory,
    [switch]$DownloadCompiler
)

$ErrorActionPreference = 'Stop'

function Copy-SetupArtifact {
    param([string]$Source, [string]$Destination)
    $name = Split-Path -Path $Source -Leaf
    $hash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash.ToLowerInvariant()
    $outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
    New-Item -ItemType Directory -Path $outputPath -Force | Out-Null
    Copy-Item -LiteralPath $Source -Destination $outputPath -Force
    Set-Content -LiteralPath (Join-Path $outputPath "$name.sha256") -Encoding Ascii -Value "$hash  $name"
    Write-Host "Installer: $(Join-Path $outputPath $name)"
}

if (-not $OutputDirectory) {
    $OutputDirectory = Join-Path $PSScriptRoot '..\..\dist\windows-host'
}
if ([bool]$AppDirectory -ne [bool]$AppOutputDirectory) {
    throw 'Supply AppDirectory and AppOutputDirectory together to build the complete Windows installer.'
}
if ($AppDirectory) {
    $appPath = (Resolve-Path -LiteralPath $AppDirectory).ProviderPath
    if (-not (Test-Path -LiteralPath $appPath -PathType Container)) {
        throw 'AppDirectory must be the Windows x64 application directory.'
    }
    $appHostPath = Join-Path $appPath 'matchdesk-host'
}

if (-not $IsccPath) {
    $compiler = Get-Command ISCC.exe -CommandType Application -ErrorAction SilentlyContinue
    if ($compiler) {
        $IsccPath = $compiler.Source
    } else {
        $IsccPath = Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'
    }
}
if (-not $DownloadCompiler -and -not (Test-Path -LiteralPath $IsccPath -PathType Leaf)) {
    throw 'Install Inno Setup 6.4.3 or supply the path to ISCC.exe with -IsccPath.'
}

$staging = Join-Path ([IO.Path]::GetTempPath()) ('windows-host-build-' + [Guid]::NewGuid())
$outputName = 'MatchDesk-Host-x64-Setup.exe'
New-Item -ItemType Directory -Path $staging | Out-Null
try {
    $manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'payloads.json') -Raw | ConvertFrom-Json
    $sunshine = @($manifest.components | Where-Object id -eq 'Sunshine')
    if ($sunshine.Count -ne 1 -or $sunshine[0].filename -cne 'sunshine.zip' -or
        $sunshine[0].url -cnotmatch '^https://github\.com/SunshineStream/Sunshine/releases/download/v[0-9.]+/Sunshine-Windows-AMD64-lite\.zip$' -or
        $sunshine[0].sha256 -cnotmatch '^[0-9a-f]{64}$' -or $sunshine[0].sourceRevision -cnotmatch '^[0-9a-f]{40}$' -or
        $sunshine[0].licenseSha256 -cnotmatch '^[0-9a-f]{64}$') {
        throw 'Invalid bundled Sunshine release metadata.'
    }
    $sunshine = $sunshine[0]
    $sunshineVersion = ([uri]$sunshine.url).Segments[-2].TrimEnd('/')
    $mirror = "https://github.com/Maximora-byte/matchdesk/releases/download/deps-sunshine-$sunshineVersion"
    $fetch = Join-Path $PSScriptRoot 'Get-SunshinePayload.ps1'
    $archive = Join-Path $staging $sunshine.filename
    if ($SunshineArchive) {
        Copy-Item -LiteralPath $SunshineArchive -Destination $archive
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ine $sunshine.sha256) {
            throw 'Sunshine archive SHA-256 mismatch.'
        }
    } else {
        & $fetch -Upstream $sunshine.url -Mirror "$mirror/Sunshine-Windows-AMD64-lite.zip" -Destination $archive -Sha256 $sunshine.sha256
    }

    $licensePath = Join-Path $staging 'Sunshine-LICENSE.txt'
    $sourceRepo = 'https://github.com/SunshineStream/Sunshine'
    $revision = $sunshine.sourceRevision
    $licenseUrl = "https://raw.githubusercontent.com/SunshineStream/Sunshine/$revision/LICENSE"
    & $fetch -Upstream $licenseUrl -Mirror "$mirror/Sunshine-LICENSE.txt" -Destination $licensePath -Sha256 $sunshine.licenseSha256
    @"
MatchDesk Setup bundles the unmodified Sunshine Windows AMD64 Lite release $sunshineVersion.
Sunshine is distributed under the GNU General Public License, version 3. See Sunshine-LICENSE.txt.

The upstream source and build scripts for this release are available at no charge:
$sourceRepo/tree/$revision

Source snapshot (dependencies fetched separately):
$mirror/Sunshine-source-$($revision.Substring(0, 9)).tar.gz

To get this exact source revision with its dependencies:
git clone ${sourceRepo}.git
cd Sunshine
git checkout --detach $revision
git submodule update --init --recursive
"@ | Set-Content -LiteralPath (Join-Path $staging 'Sunshine-SOURCE.txt') -Encoding Ascii

    if (-not (Test-Path -LiteralPath $IsccPath -PathType Leaf)) {
        $innoSetup = Join-Path $staging 'innosetup-6.4.3.exe'
        $compilerDir = Join-Path $staging 'compiler'
        $compilerUrl = 'https://github.com/jrsoftware/issrc/releases/download/is-6_4_3/innosetup-6.4.3.exe'
        $compilerSha256 = 'f3c42116542c4cc57263c5ba6c4feabfc49fe771f2f98a79d2f7628b8762723b'
        curl.exe --fail --silent --show-error --location --retry 3 --output $innoSetup $compilerUrl
        if ($LASTEXITCODE -ne 0 -or (Get-FileHash -LiteralPath $innoSetup -Algorithm SHA256).Hash -ne $compilerSha256) {
            throw 'Could not download the verified Inno Setup compiler.'
        }
        $compilerInstall = Start-Process -FilePath $innoSetup -ArgumentList @(
            '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', '/PORTABLE=1', ('/DIR="{0}"' -f $compilerDir)
        ) -Wait -WindowStyle Hidden -PassThru
        if ($compilerInstall.ExitCode -ne 0) { throw "Compiler setup failed: $($compilerInstall.ExitCode)" }
        $IsccPath = Join-Path $compilerDir 'ISCC.exe'
    }
    $IsccPath = (Resolve-Path -LiteralPath $IsccPath).ProviderPath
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
    & (Join-Path $PSScriptRoot 'Build-Display4K.ps1') -OutputDirectory $staging
    & $IsccPath "/DTailnetPayloadDir=$staging" "/O$staging" (Join-Path $PSScriptRoot 'WindowsHost.iss')
    if ($LASTEXITCODE -ne 0) {
        throw "Inno Setup compilation failed with exit code $LASTEXITCODE."
    }

    $hostSetup = Join-Path $staging $outputName
    Copy-SetupArtifact -Source $hostSetup -Destination $OutputDirectory
    if ($AppDirectory) {
        $hostOutput = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
        if ($hostOutput -ine $appHostPath) {
            Copy-SetupArtifact -Source $hostSetup -Destination $appHostPath
        }
        $appStaging = Join-Path $staging 'app'
        New-Item -ItemType Directory -Path $appStaging | Out-Null
        $appScript = Join-Path $PSScriptRoot '..\windows-app\MatchDesk.iss'
        & $IsccPath "/DMatchDeskAppDir=$appPath" "/O$appStaging" $appScript
        if ($LASTEXITCODE -ne 0) {
            throw "MatchDesk setup compilation failed with exit code $LASTEXITCODE."
        }
        Copy-SetupArtifact -Source (Join-Path $appStaging 'MatchDesk-Windows-x64-Setup.exe') -Destination $AppOutputDirectory
    }
} finally {
    $resolved = (Resolve-Path -LiteralPath $staging).ProviderPath
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
    if ($resolved.StartsWith($tempRoot + 'windows-host-build-', [StringComparison]::OrdinalIgnoreCase)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
