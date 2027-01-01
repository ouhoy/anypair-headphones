; Makes Anypair-Headphones-Setup.exe with Inno Setup 6.7 or later. build.ps1 runs it: .\build.ps1 setup
; It installs for this user only, so Windows never asks for an administrator, and the app can still update itself.
#ifndef Dist
  #define Dist "..\dist"
#endif

[Setup]
; Windows recognises an earlier install by this. Never change it: up to 1.6 the app was called Space Pro.
AppId=SpacePro
AppName=Anypair Headphones
; No version number: the app updates itself, so the one in Windows' list of apps would go stale.
AppVerName=Anypair Headphones
AppPublisherURL=https://github.com/ouhoy/anypair-headphones
PrivilegesRequired=lowest
DefaultDirName={autopf}\Anypair Headphones
ArchitecturesAllowed=x64compatible
MinVersion=10.0.19041
OutputDir={#Dist}
OutputBaseFilename=Anypair-Headphones-Setup
UninstallDisplayIcon={app}\SpacePro.exe
CloseApplications=no

; One click: welcome, install, done.
DisableWelcomePage=no
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
WizardStyle=modern dynamic windows11 hidebevels
SetupIconFile=..\..\logo\Logo.ico
WizardImageFile=light.png
WizardImageFileDynamicDark=dark.png
WizardSmallImageFile=logo.png
WizardSmallImageFileDynamicDark=logo.png

[Messages]
SetupWindowTitle=Install %1
WelcomeLabel1=Anypair Headphones
WelcomeLabel2=Your headphones, one click away. Control them from the taskbar: noise cancellation, game mode, battery and more.%n%nIt lives next to the clock, behind the ^ arrow. Drag it out of there to keep it in view.
FinishedHeadingLabel=You're all set
FinishedLabel=Anypair Headphones is installed. You'll find it next to the clock, and in the Start menu.
ClickNext=
ClickFinish=

[Files]
Source: "{#Dist}\SpacePro.exe"; DestDir: "{app}"; Flags: ignoreversion

[InstallDelete]
; The Start menu entry with the old name.
Type: files; Name: "{autoprograms}\Space Pro.lnk"

[Icons]
Name: "{autoprograms}\Anypair Headphones"; Filename: "{app}\SpacePro.exe"

[Registry]
; "Open at Login", which the app turns on and off itself. If it's on, point it at this copy.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "SpacePro"; ValueData: """{app}\SpacePro.exe"" --login"; Check: OpensAtLogin

[Run]
Filename: "{app}\SpacePro.exe"; Description: "Open Anypair Headphones"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
Type: files; Name: "{app}\SpacePro.exe.old"
Type: files; Name: "{app}\SpacePro.exe.new"
; Where Windows unpacks the app when it starts.
Type: filesandordirs; Name: "{%TEMP}\.net\SpacePro"

[Code]
// There is nothing to ask, so the first button already installs.
procedure CurPageChanged(Page: Integer);
begin
  if Page = wpWelcome then WizardForm.NextButton.Caption := SetupMessage(msgButtonInstall);
end;

function OpensAtLogin: Boolean;
begin
  Result := RegValueExists(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'SpacePro');
end;

// A running app can't be replaced or removed. It keeps nothing unsaved, so closing it loses nothing.
procedure CloseApp;
var
  Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/f /im SpacePro.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  if Code = 0 then Sleep(1000); // until Windows lets go of the file
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  CloseApp;
  Result := '';
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if Step <> usUninstall then Exit; // not before the user has said yes
  CloseApp;
  RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'SpacePro');
end;
