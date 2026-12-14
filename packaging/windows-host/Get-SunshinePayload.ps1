#Requires -Version 5.1
param(
    [Parameter(Mandatory)][string]$Upstream,
    [Parameter(Mandatory)][string]$Mirror,
    [Parameter(Mandatory)][string]$Destination,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$Sha256
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
foreach ($url in $Upstream, $Mirror) {
    curl.exe --fail --silent --show-error --location --proto '=https' --retry 2 --max-time 300 --output $Destination $url
    if ($LASTEXITCODE -ne 0) {
        if ($url -eq $Mirror) { throw "Could not download Sunshine payload from either source: $Destination" }
        Write-Warning "Upstream unavailable. Trying the MatchDesk dependency archive for $Destination."
        continue
    }
    if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ine $Sha256) {
        throw "Sunshine payload SHA-256 mismatch from $url"
    }
    return
}
