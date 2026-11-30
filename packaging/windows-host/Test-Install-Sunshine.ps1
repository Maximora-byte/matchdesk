$ErrorActionPreference = 'Stop'

$installer = Join-Path $PSScriptRoot 'Install-Sunshine.ps1'
$programFiles = [Environment]::GetFolderPath('ProgramFiles')
$testPath = Join-Path $programFiles ('Sunshine test ' + [Guid]::NewGuid().ToString('N'))
$archive = [IO.Path]::GetTempFileName()

try {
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
