#define AppVersion "1.0.0"
#ifndef PayloadDir
  #define PayloadDir "..\publish\app"
#endif

[Setup]
AppId={{DBBE9DA6-7850-4598-81A7-DA25E8C790AF}
AppName=QuickDock
AppVersion={#AppVersion}
AppPublisher=CodeAIX
VersionInfoVersion=1.0.0.1
VersionInfoDescription=QuickDock Setup
SetupArchitecture=x64
MinVersion=10.0.14393
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\QuickDock
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableWelcomePage=no
AppMutex=Local\CodeAIX.QuickDock.Windows.{username}
CloseApplications=no
RestartApplications=no
UninstallDisplayIcon={app}\QuickDock.exe
OutputDir=..\publish
OutputBaseFilename=QuickDock-{#AppVersion}-windows-x64-Setup
SetupIconFile=..\QuickDock\QuickDock.ico
WizardStyle=modern

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "zhcn"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[CustomMessages]
en.ExistingMsi=QuickDock is already installed through MSI. Uninstall that edition in Windows Settings before running this installer. Your QuickDock library will be kept.
zhcn.ExistingMsi=已通过 MSI 安装 QuickDock。请先在 Windows 设置中卸载 MSI 版，再运行此安装程序。现有 QuickDock 资料会保留。

[Files]
Source: "{#PayloadDir}\QuickDock.exe"; DestDir: "{app}"; Flags: replacesameversion

[Icons]
Name: "{userprograms}\QuickDock"; Filename: "{app}\QuickDock.exe"; WorkingDir: "{app}"

[Run]
Filename: "{app}\QuickDock.exe"; Description: "{cm:LaunchProgram,QuickDock}"; Flags: nowait postinstall skipifsilent

[Code]
function MsiQueryProductState(ProductCode: String): Integer;
  external 'MsiQueryProductStateW@msi.dll stdcall';

function InitializeSetup: Boolean;
begin
  { INSTALLSTATE_DEFAULT (5) means that the current user has the MSI installed. }
  Result := MsiQueryProductState('{4A5C14E3-F154-4ECD-B73E-3CCAB9F07453}') <> 5;
  if not Result then
    SuppressibleMsgBox(CustomMessage('ExistingMsi'), mbInformation, MB_OK, IDOK);
end;
