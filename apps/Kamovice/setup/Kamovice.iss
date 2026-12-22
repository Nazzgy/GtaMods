; Compiled by build.py against a private, allowlisted file tree.
#define Version "3.3"
[Setup]
AppId=Kamovice.Desktop.x64
AppName=Kamovice
AppVersion={#Version}
AppVerName=Kamovice Preview {#Version}
AppPublisher=GtaMods
AppSupportURL=https://github.com/Nazzgy/GtaMods
VersionInfoVersion={#Version}.0.0
VersionInfoDescription=Kamovice Preview {#Version}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
WizardStyle=modern dynamic
DefaultDirName={code:DefaultFolder}
AppendDefaultDirName=no
DisableWelcomePage=no
DisableDirPage=no
DirExistsWarning=no
DisableProgramGroupPage=yes
UsePreviousAppDir=yes
DisableReadyPage=no
SetupLogging=yes
SetupMutex=Kamovice.Desktop.Install
CloseApplications=no
RestartApplications=no
Uninstallable=not Portable
CreateUninstallRegKey=not Portable
UninstallDisplayIcon={app}\Studio\Kamovice.exe
UninstallDisplayName=Kamovice Preview {#Version}
Compression=lzma2/fast
SolidCompression=yes
OutputDir=.
OutputBaseFilename=Kamovice-Setup-x64
#ifexist "art.ico"
SetupIconFile=art.ico
#endif

[Languages]
Name: "cs"; MessagesFile: "compiler:Languages\Czech.isl"

[Messages]
WelcomeLabel1=Instalace aplikace Kamovice
WelcomeLabel2=Průvodce nainstaluje Kamovice Preview {#Version} nebo aktualizuje stávající instalaci.%n%nPřed pokračováním zavřete Kamovice. Hru ani její nastavení instalátor nemění.
SelectDirLabel3=Vyberte složku pro Kamovice. Můžete zadat i novou cestu.
SelectDirBrowseLabel=Pro novou instalaci vyberte prázdnou složku. Pro aktualizaci vyberte stávající složku Kamovice nebo její podsložku Studio.

[Tasks]
Name: "desktopicon"; Description: "Vytvořit zástupce na ploše"; Flags: unchecked; Check: not Portable

[Files]
Source: "KamoviceSupport.exe"; Flags: dontcopy
Source: "payload\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs overwritereadonly
Source: "Kamovice.install"; DestDir: "{app}"; Flags: ignoreversion; Check: not Portable

[Icons]
Name: "{userprograms}\Kamovice"; Filename: "{app}\Studio\Kamovice.exe"; WorkingDir: "{app}\Studio"; Check: not Portable
Name: "{userdesktop}\Kamovice"; Filename: "{app}\Studio\Kamovice.exe"; WorkingDir: "{app}\Studio"; Tasks: desktopicon; Check: not Portable

[Run]
Filename: "{app}\Studio\Kamovice.exe"; WorkingDir: "{app}\Studio"; Description: "Spustit Kamovice"; Flags: nowait postinstall skipifsilent unchecked; Check: not Portable

[Code]
var
  Mode, LegacyDir, Helper, Report, PlannedDir, Kind, BackupDir: String;
  Started, Completed, Checked: Boolean;
  Progress: TOutputProgressWizardPage;

function Portable: Boolean;
begin
  Result := (LegacyDir <> '') or (ExpandConstant('{param:PORTABLE|0}') = '1');
end;

function DefaultFolder(Param: String): String;
var
  Old: String;
begin
  Result := ExpandConstant('{localappdata}\Programs\Kamovice');
  if DirExists(Result) then exit;
  Old := ExpandConstant('{localappdata}\Kamovice');
  if FileExists(Old + '\Studio\Kamovice.exe') then Result := Old;
end;

function InitializeSetup: Boolean;
var
  I: Integer;
begin
  Mode := 'auto';
  Result := True;
  for I := 1 to ParamCount do
    if (ParamStr(I) = '--extract') or (ParamStr(I) = '--update') then begin
      Result := False;
      if (I = ParamCount) or (LegacyDir <> '') then exit;
      if Trim(ParamStr(I+1)) = '' then exit;
      LegacyDir := ExpandFileName(ParamStr(I+1));
      if ParamStr(I) = '--extract' then begin
        Mode := 'extract';
        LegacyDir := AddBackslash(LegacyDir) + 'Kamovice';
      end else Mode := 'update';
      Result := True;
    end;
end;

function Support(Verb, Folder: String; var Lines: TArrayOfString): String;
var
  Args: String;
  Status: Integer;
begin
  Result := 'Nelze spustit kontrolu instalace.';
  DeleteFile(Report);
  Args := Verb + ' ' + Mode + ' "' + Folder + '" "' + ExpandConstant('{srcexe}') + '" "' + Report + '"';
  if Verb = 'restore' then Args := Args + ' "' + BackupDir + '"';
  if not Exec(Helper, Args, ExpandConstant('{tmp}'), SW_HIDE, ewWaitUntilTerminated, Status) then exit;
  Result := 'Kontrola instalace selhala. Kód ' + IntToStr(Status) + '.';
  if not LoadStringsFromFile(Report, Lines) then exit;
  if Status <> 0 then begin
    if GetArrayLength(Lines) > 0 then Result := Lines[0];
    Log(Result);
    exit;
  end;
  Result := '';
end;

function Plan: String;
var
  Lines: TArrayOfString;
begin
  Result := Support('plan', RemoveBackslashUnlessRoot(WizardDirValue), Lines);
  if Result <> '' then exit;
  PlannedDir := Lines[0];
  Kind := Lines[1];
  WizardForm.DirEdit.Text := PlannedDir;
  Log('Kamovice ' + Kind + ' ' + PlannedDir);
end;

procedure InitializeWizard;
begin
  ExtractTemporaryFile('KamoviceSupport.exe');
  Helper := ExpandConstant('{tmp}\KamoviceSupport.exe');
  Report := ExpandConstant('{tmp}\result.txt');
  Progress := CreateOutputProgressPage('Příprava instalace', 'Kontrola souborů a záloha předchozí verze');
  if LegacyDir <> '' then begin
    WizardForm.DirEdit.Text := LegacyDir;
    if Plan <> '' then Abort;
  end;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := LegacyDir <> '';
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Problem: String;
begin
  Result := True;
  if (CurPageID <> wpSelectDir) or (LegacyDir <> '') then exit;
  Problem := Plan;
  if Problem <> '' then begin
    Result := False;
    SuppressibleMsgBox(Problem, mbError, MB_OK, IDOK);
  end;
end;

function UpdateReadyMemo(Space, NewLine, UserInfo, DirInfo, TypeInfo, Components,
  GroupInfo, TasksInfo: String): String;
begin
  if Kind = 'update' then
    Result := 'Aktualizace nebo oprava' + NewLine + Space +
      'Původní instalaci zálohujeme vedle cílové složky.' + NewLine + Space +
      'Projekty, nastavení a vlastní soubory zůstanou zachované.'
  else Result := 'Nová instalace';
  Result := Result + NewLine + NewLine + DirInfo;
  if TasksInfo <> '' then Result := Result + NewLine + NewLine + TasksInfo;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Lines: TArrayOfString;
begin
  if PlannedDir = '' then begin
    Result := Plan;
    if Result <> '' then exit;
  end;
  if CompareText(PlannedDir, WizardDirValue) <> 0 then begin
    Result := 'Cílová složka se změnila. Vraťte se k výběru složky.';
    exit;
  end;
  Progress.SetText('Ověřuji instalační soubory…', '');
  Progress.SetProgress(0, 3);
  Progress.Show;
  try
    { Verify all bundled files before Inno changes the destination. }
    if not Checked then begin
      try
        ExtractTemporaryFiles('{app}\*');
        Progress.SetProgress(1, 3);
        Result := Support('verify', ExpandConstant('{tmp}\') + '{app}', Lines);
        if Result <> '' then exit;
        Checked := True;
      except
        Result := GetExceptionMessage;
        exit;
      end;
    end;
    Progress.SetProgress(2, 3);
    if Kind = 'update' then Progress.SetText('Zálohuji původní instalaci…', PlannedDir)
    else Progress.SetText('Kontroluji cílovou složku…', PlannedDir);
    Result := Support('backup', PlannedDir, Lines);
    if Result <> '' then exit;
    if (CompareText(Lines[0], PlannedDir) <> 0) or (Lines[1] <> Kind) then begin
      Result := 'Obsah cílové složky se změnil. Zkontrolujte výběr složky.';
      exit;
    end;
    BackupDir := '';
    if Kind = 'update' then begin
      BackupDir := Lines[2];
      Log('Kamovice backup ' + BackupDir);
    end;
  finally
    Progress.Hide;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then Started := True;
  if CurStep = ssPostInstall then Completed := True;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if (CurPageID = wpFinished) and (BackupDir <> '') then
    WizardForm.FinishedLabel.Caption := 'Aktualizace byla dokončena.' + #13#10 + 'Záloha: ' + BackupDir;
end;

procedure DeinitializeSetup;
var
  Lines: TArrayOfString;
  Problem: String;
begin
  if Started and not Completed and (BackupDir <> '') then begin
    Problem := Support('restore', PlannedDir, Lines);
    if Problem <> '' then
      SuppressibleMsgBox(Problem + #13#10 + 'Záloha: ' + BackupDir, mbError, MB_OK, IDOK);
  end;
end;
