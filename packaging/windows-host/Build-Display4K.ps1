#Requires -Version 5.1
param([Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
$src=Join-Path $PSScriptRoot 'Display4K'
$dest=Join-Path $OutputDirectory 'Display4K'
New-Item -ItemType Directory -Path $dest -ErrorAction Stop | Out-Null
function Get-DisplayAsset([string]$Url,[string]$Path,[string]$Digest) {
    curl.exe --fail --silent --show-error --location --proto '=https' --retry 3 --max-time 180 --output $Path $Url
    if ($LASTEXITCODE -ne 0 -or (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ine $Digest) {
        throw "Could not verify $Url"
    }
}
Get-DisplayAsset 'https://github.com/VirtualDrivers/Virtual-Display-Driver/releases/download/26.12.3/VirtualDisplayDriver-x64.Driver.Only.zip' (Join-Path $dest 'driver.zip') '9238068c6288e05445381e7bfb111d71e1a554d44f5f9293d5156d181c83c066'
$zip=Join-Path $OutputDirectory 'nefcon.zip'
Get-DisplayAsset 'https://github.com/nefarius/nefcon/releases/download/v1.17.40/nefcon_v1.17.40.zip' $zip '812bae7ed7dfb7d6d2284bc7de2f8ccebc92ed2a0b1ae893c53b337096e50c1a'
$tool=Join-Path $dest 'nefconc.exe'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive=[IO.Compression.ZipFile]::OpenRead($zip)
try {
    $entry=$archive.Entries | Where-Object { $_.FullName.Replace('\','/') -eq 'x64/nefconc.exe' }
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $tool)
} finally { $archive.Dispose() }
if ((Get-FileHash -LiteralPath $tool).Hash -ine 'dd5d6ee28800a328bae8cdfc3809d38e47e10eb7755d1845255ca9067a32dd0a') {
    throw 'Incorrect x64 device installer.'
}
foreach($file in 'MTT-LICENSE.txt','nefcon-LICENSE.txt') {
    Copy-Item -LiteralPath (Join-Path $src $file) -Destination $dest
}
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$exe = Join-Path $dest 'MatchDisplay.exe'
& $csc /nologo /target:winexe /platform:x64 /optimize+ /r:System.Windows.Forms.dll /r:System.Management.dll "/out:$exe" (Join-Path $src 'MatchDisplay.cs') (Join-Path $src 'WallpaperLink.cs') (Join-Path $src 'HotkeyTask.cs') /r:Microsoft.CSharp.dll
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $exe)) { throw 'MatchDisplay build failed.' }
