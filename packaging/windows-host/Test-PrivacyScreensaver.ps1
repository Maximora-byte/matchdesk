$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot 'Show-PrivacyScreensaver.ps1'
& $scriptPath -Check
$imageStatus = & $scriptPath -ImageStatus
if ($imageStatus -cnotin @('black', 'custom')) {
    throw 'Image status must return black or custom without opening the screensaver.'
}

$directory = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString())
[void][IO.Directory]::CreateDirectory($directory)
try {
    $destination = Join-Path $directory 'profile\privacy-screensaver.image'
    if ($null -ne [MatchDeskPrivacyScreensaver]::LoadImage($destination)) {
        throw 'A profile without a saved image must use black.'
    }

    $bitmap = [Drawing.Bitmap]::new(16, 9)
    try {
        foreach ($format in @([Drawing.Imaging.ImageFormat]::Png, [Drawing.Imaging.ImageFormat]::Jpeg)) {
            $source = Join-Path $directory ('image [local].' + $format.ToString())
            $bitmap.Save($source, $format)
            [MatchDeskPrivacyScreensaver]::SaveImage($destination, $source)
            [IO.File]::Delete($source)

            $saved = [MatchDeskPrivacyScreensaver]::LoadImage($destination)
            try {
                if ($null -eq $saved -or $saved.Width -ne 16 -or $saved.Height -ne 9) {
                    throw "A selected $format must still display after deleting its source."
                }
            } finally {
                if ($null -ne $saved) { $saved.Dispose() }
            }
        }
    } finally { $bitmap.Dispose() }

    $invalid = Join-Path $directory 'broken.png'
    [IO.File]::WriteAllText($invalid, 'not an image')
    $rejected = $false
    try { [MatchDeskPrivacyScreensaver]::SaveImage($destination, $invalid) }
    catch { $rejected = $true }
    if (-not $rejected) { throw 'An invalid source must be rejected.' }
    $rejected = $false
    try { & $scriptPath -ImagePath $invalid }
    catch { $rejected = $true }
    if (-not $rejected -or (& $scriptPath -ImageStatus) -cne $imageStatus) {
        throw 'The command must reject an invalid image and retain the current selection.'
    }
    try {
        [MatchDeskPrivacyScreensaver]::SaveImage($destination, '\\network-share\images\privacy.png')
        throw 'A network path must be rejected before opening it.'
    } catch {
        if ($_.Exception.GetBaseException() -isnot [ArgumentException]) { throw }
    }
    $saved = [MatchDeskPrivacyScreensaver]::LoadImage($destination)
    if ($null -eq $saved) { throw 'A rejected image must leave the previous selection available.' }
    $saved.Dispose()

    [IO.File]::WriteAllText($destination, 'corrupt saved image')
    if ($null -ne [MatchDeskPrivacyScreensaver]::LoadImage($destination)) {
        throw 'An invalid saved image must fall back to black.'
    }
    [MatchDeskPrivacyScreensaver]::ResetImage($destination)
    if ([IO.File]::Exists($destination)) { throw 'Restoring black must remove the saved image.' }
} finally {
    [IO.Directory]::Delete($directory, $true)
}

Write-Host 'Windows privacy screensaver image checks passed.'
