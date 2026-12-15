#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Inspect', SupportsShouldProcess)]
param(
    [Parameter(ParameterSetName='Inspect')][switch]$Status,
    [Parameter(ParameterSetName='Setup')][switch]$InstallDisplay,
    [Parameter(ParameterSetName='Setup')][ValidateSet('Auto','Enable','Skip')][string]$QuickSync = 'Auto',
    [Parameter(Mandatory,ParameterSetName='Undo')][switch]$UndoQuickSync,
    [Parameter(Mandatory,ParameterSetName='Remove')][switch]$RemoveDisplay
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$driverKey = 'HKLM:\SOFTWARE\MikeTheTech\VirtualDisplayDriver'
$programFiles = [Environment]::GetFolderPath('ProgramFiles')
$hostRoot = "$programFiles\RustDesk Windows Host"
$payload = "$hostRoot\Display4K"
$systemDir = [Environment]::SystemDirectory
if ($MyInvocation.InvocationName -ne '.' -and $PSCmdlet.ParameterSetName -ne 'Inspect') {
    $env:PSModulePath = "$PSHOME\Modules;$systemDir\WindowsPowerShell\v1.0\Modules"
    $env:Path = "$systemDir;$PSHOME"
}

function Assert-ProtectedItem([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Refusing a redirected path: $Path" }
    $acl = Get-Acl -LiteralPath $Path
    $sid = [Security.Principal.SecurityIdentifier]
    $trusted = 'S-1-5-18','S-1-5-32-544','S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'
    if ($acl.GetOwner($sid).Value -notin $trusted) { throw "Untrusted owner: $Path" }
    $write = [Security.AccessControl.FileSystemRights]'Write,Delete,DeleteSubdirectoriesAndFiles,ChangePermissions,TakeOwnership'
    foreach ($ace in $acl.GetAccessRules($true,$true,$sid)) {
        if ($ace.AccessControlType -eq 'Allow' -and $ace.IdentityReference.Value -notin $trusted -and
            $ace.IdentityReference.Value -ne 'S-1-3-0' -and ([int]$ace.FileSystemRights -band ([int]$write -bor 0x50000000))) {
            throw "Untrusted write access: $Path"
        }
    }
}

function Get-IntelTarget([object[]]$Adapters) {
    $intel = @($Adapters | Where-Object {
        $_.ConfigManagerErrorCode -eq 0 -and $_.PNPDeviceID -like 'PCI\VEN_8086&*' -and $_.Name -match '^Intel.+Graphics'
    })
    if ($intel.Count -eq 1) { $intel[0].Name }
}

function Test-StreamingSockets([object[]]$Endpoints,[int[]]$SunIds) {
    foreach ($endpoint in $Endpoints) {
        if ($endpoint.OwningProcess -in $SunIds -and $endpoint.LocalPort -ne 5353) { return $true }
    }
    return $false
}

function Edit-QuickSync([string]$Text, [switch]$Undo) {
    $start = '# MatchDesk Quick Sync begin'
    $end = '# MatchDesk Quick Sync end'
    $nl = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $block = @('', $start, 'encoder = quicksync', 'hevc_mode = 0', 'av1_mode = 0', $end, '') -join $nl
    $rest = $Text
    if ($Text.Contains($block)) {
        $rest = $Text.Remove($Text.IndexOf($block, [StringComparison]::Ordinal), $block.Length)
    }
    if ($rest.Contains($start) -or $rest.Contains($end)) { throw 'Quick Sync settings were edited. Review sunshine.conf manually.' }
    if ($Undo) { return $rest }
    if ($rest.TrimStart([char]0xFEFF) -match '(?im)^[ \t]*(encoder|adapter_name|hevc_mode|av1_mode)[ \t]*=') {
        throw 'Existing Sunshine encoder settings were preserved. Review them in the Sunshine UI.'
    }
    if ($Text -cne $rest) { return $Text }
    return $Text + $block
}

function Write-ManagedConfig([string]$Path, [string]$Before, [string]$After) {
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    $temp = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllBytes($temp, $utf8.GetBytes($After))
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($Path)) -cne [Convert]::ToBase64String($utf8.GetBytes($Before))) {
            throw 'Sunshine settings changed concurrently. No settings overwritten.'
        }
        [IO.File]::Replace($temp, $Path, [NullString]::Value)
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Update-QuickSync([string]$Intel, [switch]$Undo, [switch]$Auto) {
    $sun = "$hostRoot\Sunshine"
    $conf = "$sun\config\sunshine.conf"
    $log = "$sun\config\sunshine.log"
    try {
        if (!$Undo -and (!$Intel -or !(Test-Path -LiteralPath "$systemDir\libvpl.dll" -PathType Leaf))) {
            throw 'No active Intel PCI graphics adapter with oneVPL detected.'
        }
        $service = Get-CimInstance Win32_Service -Filter "Name='SunshineService'"
        if ($service.PathName -ine ('"{0}\tools\sunshinesvc.exe"' -f $sun) -or $service.State -ne 'Running') {
            throw 'A running MatchDesk-managed Sunshine service is required.'
        }
        foreach ($path in $sun,"$sun\tools","$sun\tools\sunshinesvc.exe","$sun\sunshine.exe","$sun\.matchall-sunshine-sha256","$sun\config",$conf) {
            Assert-ProtectedItem $path
        }
        if (Test-Path -LiteralPath $log) { Assert-ProtectedItem $log }
        $original = [Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($conf))
        $updated = Edit-QuickSync $original -Undo:$Undo
        if ($original -ceq $updated) { return 'Quick Sync configuration unchanged.' }
        if ($Auto -and $original.TrimStart([char]0xFEFF) -match '(?im)^[ \t]*(capture|output_name|dd_configuration_option)[ \t]*=') {
            throw 'Existing capture settings require manual Quick Sync selection.'
        }
    } catch {
        if ($Auto) { Write-Warning $_.Exception.Message; return }
        throw
    }
    Write-ManagedConfig $conf $original $updated
    try {
        $since = [DateTime]::Now
        Restart-Service SunshineService
        (Get-Service SunshineService).WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
        for ($i=0; $i -lt 35; $i++) {
            Start-Sleep -Seconds 1
            if (!(Test-Path -LiteralPath $log)) { continue }
            Assert-ProtectedItem $log
            foreach ($line in (Get-Content -LiteralPath $log -Tail 180)) {
                if ($line -match '^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3})\]: Info: Found (?:HEVC|H\.264) encoder: (\S+) \[(\S+)\]') {
                    $stamp = [DateTime]::ParseExact($Matches[1],'yyyy-MM-dd HH:mm:ss.fff',[Globalization.CultureInfo]::InvariantCulture)
                    if ($stamp -ge $since -and ($Undo -or ($Matches[2] -eq 'hevc_qsv' -and $Matches[3] -eq 'quicksync'))) {
                        if ($Undo) { return 'Quick Sync settings removed.' }
                        return 'Sunshine confirmed HEVC Quick Sync. Test 4K60 and HDR on the client.'
                    }
                }
            }
        }
        throw 'Sunshine did not confirm the expected encoder after restart.'
    } catch {
        $failure = $_
        Write-ManagedConfig $conf $updated $original
        Restart-Service SunshineService
        (Get-Service SunshineService).WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
        if ($Auto) { Write-Warning "Restored original Sunshine settings. $failure"; return }
        throw "Restored original Sunshine settings. $failure"
    }
}

function Set-DisplayModes([xml]$Xml, [string]$Intel) {
    $t = $Xml.vdd_settings
    if ($Intel) { $t.gpu.friendlyname = $Intel }
    $t.SelectSingleNode('global').RemoveAll()
    $t.SelectSingleNode('resolutions').InnerXml = (@('3840,2160,60','2560,1600,120','2420,1668,60','2560,1920,60','2560,1600,60','2560,1440,120','2560,1440,60','1920,1080,120','1920,1080,60') | ForEach-Object {
        $x,$y,$f = $_ -split ','
        "<resolution><width>$x</width><height>$y</height><refresh_rate>$f</refresh_rate></resolution>"
    }) -join ''
    $t.colour.SDR10bit = 'true'
    $t.colour.HDRPlus = 'false'
    $t.colour.ColourFormat = 'RGB'
    $t.logging.SendLogsThroughPipe = 'false'
    $t.auto_resolutions.preferred_mode.fallback_width = '3840'
    $t.auto_resolutions.preferred_mode.fallback_height = '2160'
}

function Get-MttNode {
    Get-CimInstance Win32_PnPEntity -Filter "PNPClass='Display'" | Where-Object {
        $_.HardwareID -contains 'Root\MttVDD' -or $_.HardwareID -contains 'MttVDD'
    }
}

function Initialize-DisplayLayout {
    if ('MatchDeskPhysicalLayout' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public sealed class MatchDeskPhysicalLayout {
    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(int flags, out int n, out int k);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(int flags, ref int n, [Out]byte[] paths, ref int k, [Out]byte[] modes, IntPtr topology);
    [DllImport("user32.dll")] static extern int SetDisplayConfig(int n, byte[] paths, int k, byte[] modes, int flags);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo([In,Out]byte[] packet);
    int n, k;
    byte[] paths, modes;
    public MatchDeskPhysicalLayout() {
        if (GetDisplayConfigBufferSizes(2,out n,out k)!=0 || n<1 || n>256 || k<1 || k>1024)
            throw new InvalidOperationException("Cannot enumerate physical displays.");
        paths=new byte[72*n]; modes=new byte[64*k];
        if (QueryDisplayConfig(2,ref n,paths,ref k,modes,IntPtr.Zero)!=0 || n<1)
            throw new InvalidOperationException("Unstable display topology.");
        for (int i=0; i<n; i++) {
            int tech=BitConverter.ToInt32(paths,i*72+36);
            // An indirect driver can also report HDMI. Verify the adapter interface.
            byte[] adapter=new byte[276];
            BitConverter.GetBytes(4).CopyTo(adapter,0);
            BitConverter.GetBytes(adapter.Length).CopyTo(adapter,4);
            Array.Copy(paths,i*72+20,adapter,8,8);
            if ((tech!=int.MinValue && (tech<0 || tech>14)) || DisplayConfigGetDeviceInfo(adapter)!=0 ||
                !System.Text.Encoding.Unicode.GetString(adapter,20,256).StartsWith(@"\\?\PCI#",StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Restore physical displays and disconnect virtual screens first.");
        }
        if (SetDisplayConfig(n,paths,k,modes,32|64)!=0)
            throw new InvalidOperationException("Cannot validate the original physical layout.");
    }
    public bool Restore() {
        if (SetDisplayConfig(n,paths,k,modes,32|128|512)!=0) return false;
        MatchDeskPhysicalLayout active=new MatchDeskPhysicalLayout();
        if (n!=active.n) return false;
        for(int x=0; x<n*72; x+=72) {
            bool found=false;
            for(int y=0; y<n*72; y+=72) {
                if(BitConverter.ToInt64(paths,x+20)!=BitConverter.ToInt64(active.paths,y+20) ||
                   BitConverter.ToInt32(paths,x+28)!=BitConverter.ToInt32(active.paths,y+28)) continue;
                int before=64*BitConverter.ToInt32(paths,x+12)+16;
                int after=64*BitConverter.ToInt32(active.paths,y+12)+16;
                for(int i=0; i<20; i+=4)
                    if(BitConverter.ToInt32(modes,before+i)!=BitConverter.ToInt32(active.modes,after+i)) return false;
                if(BitConverter.ToInt32(paths,x+40)!=BitConverter.ToInt32(active.paths,y+40) ||
                   (long)BitConverter.ToUInt32(paths,x+48)*BitConverter.ToUInt32(active.paths,y+52)!=
                   (long)BitConverter.ToUInt32(paths,x+52)*BitConverter.ToUInt32(active.paths,y+48)) return false;
                found=true;
            }
            if (!found) return false;
        }
        return true;
    }
}
'@
}

function Restore-PhysicalLayout($Layout) {
    for ($i=0; $i -lt 4; $i++) {
        try { if ($Layout.Restore()) { return } }
        catch { if ($i -eq 3) { throw } }
        Start-Sleep -Seconds 2
    }
    throw 'Original display layout could not be verified. Reconnect the original screens.'
}

function Invoke-PnpTool {
    & "$systemDir\pnputil.exe" @args | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Windows driver operation returned $LASTEXITCODE. Check Device Manager and reboot if required." }
}

function Assert-SignedPayload([string]$Path,[string]$Publisher) {
    Assert-ProtectedItem $Path
    $sig = Get-AuthenticodeSignature -LiteralPath $Path
    if ($sig.Status -ne 'Valid' -or !$sig.SignerCertificate.Subject.StartsWith("CN=$Publisher,")) {
        throw "Invalid driver package signature: $Path"
    }
}

function Clear-DisplayRegistration([string]$Stage) {
    $current = Get-ItemProperty -LiteralPath $driverKey
    if ($current.VDDPATH -ine $Stage) { throw 'The MTT settings directory changed. Registration preserved.' }
    if ($current.MatchDesk4KNode) { Remove-ItemProperty -LiteralPath $driverKey -Name MatchDesk4KNode }
    Remove-ItemProperty -LiteralPath $driverKey -Name VDDPATH
    $key = Get-Item -LiteralPath $driverKey
    if (!$key.ValueCount -and !$key.SubKeyCount) { Remove-Item -LiteralPath $driverKey }
}

function Install-OptionalDisplay([string]$Intel) {
    if ((Test-Path -LiteralPath $driverKey) -or @(Get-MttNode).Count) {
        return 'Preserved existing MTT device or configuration.'
    }
    $archive = "$payload\driver.zip"
    $helper = "$payload\nefconc.exe"
    Assert-ProtectedItem $payload
    Assert-ProtectedItem $archive
    Assert-ProtectedItem $helper
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ine '9238068c6288e05445381e7bfb111d71e1a554d44f5f9293d5156d181c83c066' -or
        (Get-FileHash -LiteralPath $helper -Algorithm SHA256).Hash -ine 'dd5d6ee28800a328bae8cdfc3809d38e47e10eb7755d1845255ca9067a32dd0a') {
        throw 'Unverified MTT or nefcon payload.'
    }
    Assert-SignedPayload $helper 'Nefarius Software Solutions e.U.'
    $stage = Join-Path $payload ('managed-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    Assert-ProtectedItem $stage
    Expand-Archive -LiteralPath $archive -DestinationPath "$stage\driver"
    foreach ($name in 'MttVDD.cat','MttVDD.dll') { Assert-SignedPayload "$stage\driver\$name" 'SignPath Foundation' }
    [xml]$xml = Get-Content -LiteralPath "$stage\driver\vdd_settings.xml" -Raw -Encoding UTF8
    Set-DisplayModes $xml $Intel
    $xml.Save("$stage\vdd_settings.xml")
    $inf = "$stage\driver\MttVDD.inf"
    Initialize-DisplayLayout
    $layout = [MatchDeskPhysicalLayout]::new()
    Invoke-PnpTool /add-driver $inf
    if ((Test-Path -LiteralPath $driverKey) -or @(Get-MttNode).Count) { throw 'MTT state changed during staging.' }
    if (!(Test-Path -LiteralPath 'HKLM:\SOFTWARE\MikeTheTech')) { New-Item -Path 'HKLM:\SOFTWARE\MikeTheTech' | Out-Null }
    New-Item -Path $driverKey | Out-Null
    New-ItemProperty -LiteralPath $driverKey -Name VDDPATH -Value $stage -PropertyType String | Out-Null
    $created = $null
    try {
        & $helper --create-device-node --hardware-id 'Root\MttVDD' --class-name 'Display' --class-guid '{4D36E968-E325-11CE-BFC1-08002BE10318}' --no-duplicates | Out-Host
        if ($LASTEXITCODE -ne 0) { throw 'Could not create MTT display device.' }
        for ($i=0; $i -lt 10; $i++) {
            $nodes = @(Get-MttNode)
            if ($nodes.Count) { break }
            Start-Sleep -Milliseconds 500
        }
        if ($nodes.Count -ne 1 -or $nodes[0].DeviceID -notmatch '^ROOT\\DISPLAY\\[0-9]{4}$') {
            throw 'Unable to identify the newly created display node.'
        }
        $created = $nodes[0].DeviceID
        New-ItemProperty -LiteralPath $driverKey -Name MatchDesk4KNode -Value $created -PropertyType String | Out-Null
        Invoke-PnpTool /add-driver $inf /install
        Start-Sleep -Seconds 6
        $nodes = @(Get-MttNode)
        if ($nodes.Count -ne 1 -or $nodes[0].DeviceID -ine $created -or $nodes[0].Status -ne 'OK') {
            throw 'MTT driver failed to start.'
        }
        Restore-PhysicalLayout $layout
    } catch {
        $failure = $_
        try {
            $nodes = @(Get-MttNode)
            if ($created -and $nodes.Count -eq 1 -and $nodes[0].DeviceID -ieq $created) {
                Invoke-PnpTool /remove-device $created
                Clear-DisplayRegistration $stage
            } elseif (!$nodes.Count) {
                Clear-DisplayRegistration $stage
            }
        } finally { Restore-PhysicalLayout $layout }
        throw $failure
    }
    return 'MTT display ready. Physical layout restored.'
}

function Remove-OptionalDisplay {
    $nodes = @(Get-MttNode)
    if (!(Test-Path -LiteralPath $driverKey) -and !$nodes.Count) { return 'No MTT driver to remove.' }
    $state = Get-ItemProperty -LiteralPath $driverKey
    $stage = $state.VDDPATH
    if ($nodes.Count -ne 1 -or $state.MatchDesk4KNode -notmatch '^ROOT\\DISPLAY\\[0-9]{4}$' -or
        $nodes[0].DeviceID -ine $state.MatchDesk4KNode -or
        $stage -notmatch ('^'+[regex]::Escape($payload)+'\\managed-[a-f0-9]{32}$')) {
        throw 'External or modified MTT installation preserved.'
    }
    Assert-ProtectedItem $payload
    Assert-ProtectedItem $stage
    Initialize-DisplayLayout
    $layout = [MatchDeskPhysicalLayout]::new()
    try { Invoke-PnpTool /remove-device $nodes[0].DeviceID }
    finally { Restore-PhysicalLayout $layout }
    Clear-DisplayRegistration $stage
    return 'Removed the managed display node. Windows driver store and settings backup retained.'
}

if ($MyInvocation.InvocationName -eq '.') { return }
if ($PSCmdlet.ParameterSetName -eq 'Inspect') {
    $mtt = @(Get-MttNode)
    [pscustomobject]@{
        MttDevices = $mtt.Count
        MttPresent = [bool]($mtt | Where-Object Status -eq 'OK')
        IntelGraphics = Get-IntelTarget @(Get-CimInstance Win32_VideoController)
        OneVplPresent = Test-Path -LiteralPath "$systemDir\libvpl.dll" -PathType Leaf
    }
    return
}
if (!$PSCmdlet.ShouldProcess($hostRoot, 'Change optional display or Quick Sync settings')) { return }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if (![Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run from an elevated Windows PowerShell session.'
}
if (![Environment]::Is64BitProcess -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64' -or
    $PSScriptRoot -ine $hostRoot -or $PSCommandPath -ine "$hostRoot\Enable-4KDisplay.ps1") {
    throw 'Only the installed script on native Windows x64 is supported.'
}
Set-Location -LiteralPath $systemDir
foreach ($path in $programFiles,$hostRoot,$PSCommandPath) { Assert-ProtectedItem $path }
$lockPath = "$hostRoot\.display4k.lock"
if (Test-Path -LiteralPath $lockPath) { Assert-ProtectedItem $lockPath }
$lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
$displayLease = $null
try {
    if ($InstallDisplay -or $RemoveDisplay) {
        $created = $false
        $displayLease = [Threading.EventWaitHandle]::new($false, 'ManualReset', 'Local\MatchDesk.VirtualDisplay.v1', [ref]$created)
        if (!$created) { throw 'Restore the active virtual display before changing its driver.' }
    }
    $sunIds = @(Get-Process -Name sunshine -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
    if ($sunIds.Count -and (Test-StreamingSockets @(Get-CimInstance -Namespace root/StandardCimv2 -ClassName MSFT_NetUDPEndpoint) $sunIds)) {
        throw 'Stop active Sunshine streams before making changes.'
    }
    if ($RemoveDisplay) { Remove-OptionalDisplay; return }
    if ($UndoQuickSync) { Update-QuickSync -Undo; return }
    $intel = Get-IntelTarget @(Get-CimInstance Win32_VideoController)
    if ($InstallDisplay) { Install-OptionalDisplay $intel }
    if ($QuickSync -ne 'Skip') { Update-QuickSync $intel -Auto:($QuickSync -eq 'Auto') }
} finally {
    if ($displayLease) { $displayLease.Dispose() }
    $lock.Dispose()
}
