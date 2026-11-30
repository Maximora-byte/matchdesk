#define BundleName "RustDesk Windows Host"
#define BundleVersion "0.1.0"

[Setup]
AppId={{241AC365-6CBF-4C62-9A59-01D9E9738C99}
AppName={#BundleName}
AppVersion={#BundleVersion}
DefaultDirName={autopf}\{#BundleName}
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
OutputBaseFilename=WindowsHost-x64-Setup
Compression=lzma2

[Messages]
ReadyLabel2a=Setup needs Internet access to download any missing components from their official sources.
ReadyLabel2b=Setup needs Internet access to download any missing components from their official sources.

[Files]
Source: "Install-Host.ps1"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "Install-Sunshine.ps1"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "Open-Host.ps1"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "payloads.json"; DestDir: "{tmp}"; Flags: dontcopy noencryption
Source: "Install-Host.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Install-Sunshine.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Open-Host.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "payloads.json"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{commonprograms}\{#BundleName}"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File ""{app}\Open-Host.ps1"""; WorkingDir: "{app}"

[UninstallRun]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File ""{app}\Install-Sunshine.ps1"" -InstallRoot ""{app}\Sunshine"" -Uninstall"; WorkingDir: "{app}"; Flags: runhidden logoutput; RunOnceId: "RemoveManagedSunshine"

[Code]
var
  HostInstallExitCode: Integer;
  HostInstallComplete: Boolean;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  TempDir, AppDir, Params: String;
begin
  Result := '';
  if HostInstallComplete then
    Exit;

  AppDir := RemoveBackslashUnlessRoot(ExpandConstant('{app}'));
  if CompareText(AppDir, ExpandConstant('{autopf}\{#BundleName}')) <> 0 then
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
    if not ExecAndLogOutput(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      Params, TempDir, SW_SHOWNORMAL, ewWaitUntilTerminated, HostInstallExitCode, nil) then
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

function NeedRestart: Boolean;
begin
  Result := HostInstallExitCode = 3010;
end;

function GetCustomSetupExitCode: Integer;
begin
  Result := HostInstallExitCode;
end;
