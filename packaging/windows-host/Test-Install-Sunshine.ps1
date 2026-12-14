$ErrorActionPreference = 'Stop'

$installer = Join-Path $PSScriptRoot 'Install-Sunshine.ps1'
$programFiles = [Environment]::GetFolderPath('ProgramFiles')
$testPath = Join-Path $programFiles ('Sunshine test ' + [Guid]::NewGuid().ToString('N'))
$archive = [IO.Path]::GetTempFileName()

try {
    & {
        $manifest = Get-Content (Join-Path $PSScriptRoot 'payloads.json') -Raw | ConvertFrom-Json
        $sunshine = $manifest.components | Where-Object id -eq 'Sunshine'
        $version = $sunshine.url.Split('/')[-2]
        $expected = "https://github.com/Maximora-byte/matchdesk/releases/download/deps-sunshine-$version/Sunshine-Windows-AMD64-lite.zip"
        $calls = [Collections.Generic.List[string]]::new()
        function curl.exe {
            $calls.Add($args[-1])
            $global:LASTEXITCODE = 22
        }
        try {
            & (Join-Path $PSScriptRoot 'Build-WindowsHost.ps1') -IsccPath $archive
            throw 'Build continued after both Sunshine downloads failed.'
        } catch {
            if ($_.Exception.Message -notmatch 'either source') { throw }
        }
        if ($calls.Count -ne 2 -or $calls[0] -cne $sunshine.url -or $calls[1] -cne $expected) {
            throw "Unexpected Sunshine release fallback: $calls"
        }
    }

    & {
        $fetch = Join-Path $PSScriptRoot 'Get-SunshinePayload.ps1'
        $calls = [Collections.Generic.List[string]]::new()
        $fixture = [Text.Encoding]::ASCII.GetBytes('fixture')
        [IO.File]::WriteAllBytes($archive, $fixture)
        $digest = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
        function curl.exe {
            $calls.Add($args[-1])
            [IO.File]::WriteAllBytes($archive, $fixture)
            $global:LASTEXITCODE = if ($args[-1] -eq 'upstream') { 22 } else { 0 }
        }
        & $fetch -Upstream upstream -Mirror mirror -Destination $archive -Sha256 $digest
        if (($calls -join ',') -ne 'upstream,mirror') { throw 'Missing release must use the pinned mirror.' }
        foreach ($url in 'upstream', 'available') {
            $calls.Clear()
            try {
                & $fetch -Upstream $url -Mirror mirror -Destination $archive -Sha256 ('0' * 64)
                throw 'Invalid Sunshine bytes accepted.'
            } catch {
                if ($_.Exception.Message -notmatch 'SHA-256 mismatch') { throw }
            }
            if ($url -eq 'available' -and $calls.Count -ne 1) { throw 'Do not mask upstream corruption.' }
        }
    }

    & {
        function Get-CimInstance {
            param($ClassName, $Filter)
            if ($ClassName -eq 'Win32_Service' -and $Filter -match 'SunshineService') {
                [pscustomobject]@{ Name = 'SunshineService'; PathName = '"C:\Existing Sunshine\tools\sunshinesvc.exe"' }
            }
        }

        $result = & $installer -ArchivePath "$archive.absent" -InstallRoot $testPath
        if ($result -ne 'Preserved') { throw 'Existing third-party Sunshine service should be reused.' }

        $result = & $installer -Probe -InstallRoot $testPath
        if ($result -ne 'Preserved') { throw 'Existing third-party Sunshine service should require no payload download.' }

        $result = & $installer -Uninstall -InstallRoot $testPath
        if ($result -ne 'Preserved') { throw 'Uninstall must preserve a third-party Sunshine service.' }
    }

    & {
        function Get-CimInstance {
            [pscustomobject]@{ Name = 'SunshineSvc'; PathName = '"C:\Legacy Sunshine\tools\sunshinesvc.exe"' }
        }

        $result = & $installer -ArchivePath $archive -InstallRoot $testPath
        if ($result -ne 'Preserved') { throw 'Legacy Sunshine service should be reused.' }
    }

    & {
        function Get-CimInstance { }

        $result = & $installer -Probe -InstallRoot $testPath
        if ($result -ne 'NeedsArchive') { throw 'An empty installation root should require a payload download.' }

        try {
            & $installer -ArchivePath $archive -InstallRoot $testPath
            throw 'Installer accepted a non-Sunshine archive.'
        } catch {
            if ($_.Exception.Message -notmatch 'Sunshine archive SHA-256') { throw }
        }
    }

    if (Test-Path -LiteralPath $testPath) { throw 'Preflight must leave the installation root untouched.' }
    Write-Host 'Sunshine installer preflight checks passed.'
} finally {
    Remove-Item -LiteralPath $archive -Force
}
