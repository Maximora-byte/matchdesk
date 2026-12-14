#define BundleName "MatchDesk Host"
#define BundleVersion "0.5.4"
#define InstallDirectory "RustDesk Windows Host"

[Setup]
AppId={{241AC365-6CBF-4C62-9A59-01D9E9738C99}
AppName={#BundleName}
AppVersion={#BundleVersion}
DefaultDirName={autopf}\{#InstallDirectory}
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableStartupPrompt=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0
SetupMutex=Global\RustDeskWindowsHostSetup
SetupLogging=yes
CloseApplications=no
OutputBaseFilename=MatchDesk-Host-x64-Setup
SetupIconFile=..\..\flutter\windows\runner\resources\app_icon.ico
Compression=lzma2

[Messages]
ReadyLabel2a=Sunshine and MatchDesk Tailnet are included. Full host setup needs Internet access if RustDesk is missing.
ReadyLabel2b=Sunshine and MatchDesk Tailnet are included. Full host setup needs Internet access if RustDesk is missing.

[Files]
Source: "Display4K\README.md"; DestDir: "{app}\Display4K"; Flags: ignoreversion
Source: "{#TailnetPayloadDir}\Display4K\*"; DestDir: "{app}\Display4K"; Flags: ignoreversion
Source: "Enable-4KDisplay.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#TailnetPayloadDir}\MatchDeskTailnet.exe"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "{#TailnetPayloadDir}\sunshine.zip"; DestDir: "{tmp}"; Flags: dontcopy noencryption nocompression
Source: "{#TailnetPayloadDir}\Sunshine-LICENSE.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#TailnetPayloadDir}\Sunshine-SOURCE.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#TailnetPayloadDir}\MatchDeskTailnet-NOTICES.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "Install-Tailnet.ps1"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "Install-Tailnet.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Install-Host.ps1"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "Install-Sunshine.ps1"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "Open-Host.ps1"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "payloads.json"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "Install-Host.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Install-Sunshine.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Open-Host.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Set-StreamPrivacy.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Show-PrivacyScreensaver.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Test-StrictSunshineCandidate.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Read-VerifiedX64Candidate.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Test-DisplayRecoveryCandidatePair.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "payloads.json"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\flutter\windows\runner\resources\app_icon.ico"; DestDir: "{app}"; DestName: "MatchDesk.ico"; Flags: ignoreversion

[InstallDelete]
Type: files; Name: "{commonprograms}\RustDesk Windows Host.lnk"; Check: InstallFullHost

[Icons]
Name: "{commonprograms}\{#BundleName}"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File ""{app}\Open-Host.ps1"""; WorkingDir: "{app}"; IconFilename: "{app}\MatchDesk.ico"; Check: InstallFullHost

[Code]
var
  HostInstallExitCode: Integer;
  HostInstallComplete: Boolean;

function InstallFullHost: Boolean;
begin
  Result := ExpandConstant('{param:StreamingOnly|0}') <> '1';
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  TempDir, AppDir, Params: String;
begin
  Result := '';
  if HostInstallComplete then
    Exit;

  AppDir := RemoveBackslashUnlessRoot(ExpandConstant('{app}'));
  if CompareText(AppDir, ExpandConstant('{autopf}\{#InstallDirectory}')) <> 0 then
  begin
    Result := 'Setup requires its default Program Files location for the managed service.';
    Exit;
  end;

  try
    ExtractTemporaryFiles('{tmp}\*');
    TempDir := ExpandConstant('{tmp}');
    Params := '-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "' +
      TempDir + '\Install-Host.ps1" -PayloadDirectory "' + TempDir +
      '" -InstallRoot "' + AppDir + '"';
    if not InstallFullHost then
      Params := Params + ' -StreamingOnly';
    if not ExecAndLogOutput(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      Params, TempDir, SW_HIDE, ewWaitUntilTerminated, HostInstallExitCode, nil) then
      Result := 'Could not start the Windows host installer. ' + SysErrorMessage(HostInstallExitCode)
    else
    begin
      Log('Windows host installer exit code: ' + IntToStr(HostInstallExitCode));
      HostInstallComplete := (HostInstallExitCode = 0) or (HostInstallExitCode = 3010);
      if not HostInstallComplete then
        Result := 'The Windows host installation failed (code ' + IntToStr(HostInstallExitCode) +
          '). See the setup log: ' + ExpandConstant('{log}');
    end;
  except
    Result := GetExceptionMessage;
  end;
end;

function ManagedMttInstalled: Boolean;
var
  Key, Node, Stage, Prefix, DeviceClass, Ids: String;
  I: Integer;
begin
  Result := False;
  Key := 'SOFTWARE\MikeTheTech\VirtualDisplayDriver';
  if not RegQueryStringValue(HKLM64, Key, 'MatchDesk4KNode', Node) then Exit;
  if not RegQueryStringValue(HKLM64, Key, 'VDDPATH', Stage) then Exit;
  Prefix := 'ROOT\DISPLAY\';
  if (Length(Node) <> Length(Prefix) + 4) or
     (CompareText(Copy(Node, 1, Length(Prefix)), Prefix) <> 0) then Exit;
  for I := Length(Prefix) + 1 to Length(Node) do
    if Pos(Copy(Node, I, 1), '0123456789') = 0 then Exit;
  Prefix := ExpandConstant('{autopf}\{#InstallDirectory}\Display4K\managed-');
  if (Length(Stage) <> Length(Prefix) + 32) or
     (CompareText(Copy(Stage, 1, Length(Prefix)), Prefix) <> 0) then Exit;
  for I := Length(Prefix) + 1 to Length(Stage) do
    if Pos(Copy(Stage, I, 1), '0123456789abcdefABCDEF') = 0 then Exit;
  Key := 'SYSTEM\CurrentControlSet\Enum\' + Node;
  if not RegQueryStringValue(HKLM64, Key, 'ClassGUID', DeviceClass) then Exit;
  if CompareText(DeviceClass, '{4d36e968-e325-11ce-bfc1-08002be10318}') <> 0 then Exit;
  if not RegQueryMultiStringValue(HKLM64, Key, 'HardwareID', Ids) then Exit;
  Ids := #0 + Lowercase(Ids) + #0;
  Result := (Pos(#0 + 'root\mttvdd' + #0, Ids) > 0) or (Pos(#0 + 'mttvdd' + #0, Ids) > 0);
end;

function InitializeUninstall(): Boolean;
var
  Reason: String;
begin
  Result := not ManagedMttInstalled;
  if not Result then
  begin
    Reason := 'Restore physical displays (Ctrl+Alt+F11), stop display hotkeys, and remove the managed virtual display in MatchDesk before uninstalling MatchDesk Host.' + #13#10 +
      'Alternatively, run the installed Enable-4KDisplay.ps1 -RemoveDisplay as administrator after restoring displays.';
    Log(Reason);
    SuppressibleMsgBox(Reason, mbError, MB_OK, IDOK);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  AppDir, Params: String;
  CleanupExitCode: Integer;
begin
  if CurUninstallStep <> usUninstall then
    Exit;
  AppDir := ExpandConstant('{app}');
  Params := '-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "' +
    AppDir + '\Install-Tailnet.ps1" -Uninstall';
  if not ExecAndLogOutput(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    Params, AppDir, SW_HIDE, ewWaitUntilTerminated, CleanupExitCode, nil) then
    RaiseException('Could not start Tailnet cleanup. ' + SysErrorMessage(CleanupExitCode));
  if CleanupExitCode <> 0 then
    RaiseException('Tailnet cleanup failed. See the uninstall log.');
  Params := '-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "' +
    AppDir + '\Install-Sunshine.ps1" -InstallRoot "' + AppDir + '\Sunshine" -Uninstall';
  if not ExecAndLogOutput(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    Params, AppDir, SW_HIDE, ewWaitUntilTerminated, CleanupExitCode, nil) then
    RaiseException('Could not start Sunshine cleanup. ' + SysErrorMessage(CleanupExitCode));
  if CleanupExitCode <> 0 then
    RaiseException('Sunshine cleanup failed. See the uninstall log.');
end;

function NeedRestart: Boolean;
begin
  Result := HostInstallExitCode = 3010;
end;

function GetCustomSetupExitCode: Integer;
begin
  Result := HostInstallExitCode;
end;
