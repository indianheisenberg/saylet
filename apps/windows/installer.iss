; Installs for the current user, so no administrator is needed. Run by build.ps1.
[Setup]
AppId={{6E0C7C1B-5B0B-4C57-9E3A-0B1B7C4A5A11}
AppName=Saylet
AppVersion={#Version}
AppPublisher=Saylet
AppPublisherURL=https://github.com/indianheisenberg/saylet
VersionInfoVersion={#Version}
DefaultDirName={autopf}\Saylet
PrivilegesRequired=lowest
MinVersion=10.0.18362
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableDirPage=yes
DisableProgramGroupPage=yes
CloseApplications=no
WizardStyle=modern
SetupIconFile=Saylet.ico
UninstallDisplayIcon={app}\Saylet.exe
OutputDir=..\..\build
OutputBaseFilename=Saylet-windows-setup
Compression=lzma2

[Tasks]
Name: startup; Description: "Start Saylet with Windows"

[Files]
Source: "..\..\build\windows\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Saylet"; Filename: "{app}\Saylet.exe"

[Registry]
; Not on updates: the user may have turned it off in Saylet since.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Saylet"; ValueData: """{app}\Saylet.exe"" --background"; Tasks: startup; Check: not WizardSilent
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Saylet"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\Saylet.exe"; Description: "Open Saylet"; Flags: nowait postinstall skipifsilent
Filename: "{app}\Saylet.exe"; Parameters: "--background"; Flags: nowait; Check: WizardSilent

[UninstallDelete]
Type: filesandordirs; Name: "{localappdata}\Saylet\models"

[Code]
{ An update is started by Saylet itself, which is about to quit. }
procedure CloseSaylet;
var
  I, Code: Integer;
begin
  for I := 1 to 30 do
  begin
    if not CheckForMutexes('Local\Saylet') then Exit;
    if I = 15 then Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM Saylet.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
    Sleep(200);
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  CloseSaylet;
  Result := '';
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if Step = usUninstall then CloseSaylet;
  if (Step = usPostUninstall) and DirExists(ExpandConstant('{localappdata}\Saylet')) and not UninstallSilent then
    if MsgBox('Also delete your dictation history, dictionary and settings from this PC?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      DelTree(ExpandConstant('{localappdata}\Saylet'), True, True, True);
end;
