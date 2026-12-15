#define BundleName "MatchDesk Host"
#define BundleVersion "0.5.6"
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
Name: "{commonprograms}\MatchDesk - Disable display hotkeys at sign-in"; Filename: "{app}\Display4K\MatchDisplay.exe"; Parameters: "unpin"; WorkingDir: "{app}\Display4K"; IconFilename: "{app}\MatchDesk.ico"
Name: "{commonprograms}\{#BundleName}"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File ""{app}\Open-Host.ps1"""; WorkingDir: "{app}"; IconFilename: "{app}\MatchDesk.ico"; Check: InstallFullHost

[Code]
var
  HostInstallExitCode: Integer;
  HostInstallComplete: Boolean;

function InstallFullHost: Boolean;
begin
  Result := ExpandConstant('{param:StreamingOnly|0}') <> '1';
end;

function InstalledControllerRunning(Controller: String): Boolean;
var
  Locator, Services, Processes, Proc: Variant;
  I: Integer;
  Image: String;
begin
  Result := False;
  if not FileExists(Controller) then Exit;
  { Query every session, including legacy controllers and their watchdogs.
    A per-user copy also uses MatchDisplay.exe and shares the hotkey events. }
  Locator := CreateOleObject('WbemScripting.SWbemLocator');
  Services := Locator.ConnectServer('.', 'root\CIMV2');
  Processes := Services.ExecQuery('SELECT ExecutablePath FROM Win32_Process WHERE Name=''MatchDisplay.exe''');
  for I := 0 to Processes.Count - 1 do
  begin
    Proc := Processes.ItemIndex(I);
    Image := Proc.ExecutablePath;
    if (Image = '') or (CompareText(Image, Controller) = 0) then
    begin
      Result := True;
      Exit;
    end;
  end;
end;

function HasDisplayHotkeyTask(Controller: String): Boolean;
var
  Scheduler, Root, Tasks, Task, Definition, Actions, Action: Variant;
  I: Integer;
  Prefix, Name, Image, Params: String;
begin
  Result := False;
  Prefix := 'MatchDesk.DisplayHotkeys.S-1-';
  Scheduler := CreateOleObject('Schedule.Service');
  Scheduler.Connect();
  Root := Scheduler.GetFolder('\');
  Tasks := Root.GetTasks(1); { Include hidden tasks in the root folder only. }
  for I := 1 to Tasks.Count do
  begin
    Task := Tasks.Item[I];
    Name := Task.Name;
    if CompareText(Copy(Name, 1, Length(Prefix)), Prefix) = 0 then
    begin
      Definition := Task.Definition;
      if Definition.RegistrationInfo.Description = 'MatchDesk display hotkeys (per-user v1)' then
      begin
        Actions := Definition.Actions;
        if Actions.Count = 1 then
        begin
          Action := Actions.Item[1];
          Image := Action.Path;
          Params := Action.Arguments;
          if (CompareText(Image, Controller) = 0) and
             (CompareText(Trim(Params), 'resident') = 0) then
          begin
            Result := True;
            Exit;
          end;
        end;
      end;
    end;
  end;
end;

function CheckDisplayHotkeys(Uninstalling: Boolean): String;
var
  Controller: String;
begin
  Result := '';
  Controller := ExpandConstant('{app}\Display4K\MatchDisplay.exe');
  try
    if InstalledControllerRunning(Controller) then
      Result := 'MatchDesk display hotkeys are running. Restore physical displays (Ctrl+Alt+F11), stop display hotkeys in MatchDesk in each active Windows session, then retry.'
    else if Uninstalling then
      if HasDisplayHotkeyTask(Controller) then
        Result := 'Disable MatchDesk display hotkeys at sign-in for each enrolled Windows account before uninstalling. Restore physical displays (Ctrl+Alt+F11), stop display hotkeys, then select "MatchDesk - Disable display hotkeys at sign-in" in Start.';
  except
    Result := 'Could not verify MatchDesk display hotkeys. Check Windows Management Instrumentation and Task Scheduler, then retry. ' + GetExceptionMessage;
  end;
  if Result <> '' then Log(Result);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  TempDir, AppDir, Params: String;
begin
  Result := CheckDisplayHotkeys(False);
  if Result <> '' then Exit;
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
      if HostInstallComplete then
        { A different Windows session could have logged in during service setup. }
        Result := CheckDisplayHotkeys(False)
      else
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
  Reason := CheckDisplayHotkeys(True);
  Result := Reason = '';
  if not Result then
  begin
    SuppressibleMsgBox(Reason, mbError, MB_OK, IDOK);
    Exit;
  end;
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
  AppDir, Params, Reason: String;
  CleanupExitCode: Integer;
begin
  if CurUninstallStep <> usUninstall then
    Exit;
  Reason := CheckDisplayHotkeys(True);
  if Reason <> '' then RaiseException(Reason);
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
