#define AppVersion "1.0.0"

#ifdef Arm64
  #define Architecture "arm64"
  #define TargetDir "aarch64-pc-windows-msvc\release"
#else
  #define Architecture "x64"
  #define TargetDir "release"
#endif

[Setup]
AppId={code:GetAppId}
UsePreviousLanguage=no
AppName=ClassicChat
AppVersion={#AppVersion}
AppPublisher=stack1245
VersionInfoVersion={#AppVersion}.0
VersionInfoDescription=ClassicChat Setup {#AppVersion}
WizardStyle=modern
DisableProgramGroupPage=yes
RestartApplications=no
DefaultDirName={localappdata}\Programs\ClassicChat
PrivilegesRequired=lowest
#ifdef Arm64
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
#else
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
#endif
MinVersion=10.0.17763
SetupIconFile=..\src-tauri\icons\icon.ico
UninstallDisplayIcon={app}\classicchat.exe
OutputDir=..\dist
OutputBaseFilename=ClassicChat-{#AppVersion}-{#Architecture}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "korean"; MessagesFile: "compiler:Languages\Korean.isl"

[CustomMessages]
english.LaunchAtLogin=Start ClassicChat in the background when I sign in to Windows
korean.LaunchAtLogin=Windows 로그인 시 ClassicChat을 백그라운드에서 시작

[Tasks]
Name: "login"; Description: "{cm:LaunchAtLogin}"; Flags: unchecked; Check: IsNormalInstall
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\src-tauri\icons\tasks\*.ico"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src-tauri\target\{#TargetDir}\classicchat.exe"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userstartup}\ClassicChat"; Filename: "{app}\classicchat.exe"; Parameters: "--startup"; AppUserModelID: "io.github.stack1245.classicchat"; Tasks: login; Check: IsNormalInstall
Name: "{userprograms}\ClassicChat"; Filename: "{app}\classicchat.exe"; AppUserModelID: "io.github.stack1245.classicchat"; Check: IsNormalInstall
Name: "{userdesktop}\ClassicChat"; Filename: "{app}\classicchat.exe"; AppUserModelID: "io.github.stack1245.classicchat"; Tasks: desktopicon; Check: IsNormalInstall

[Run]
Filename: "{app}\classicchat.exe"; Description: "{cm:LaunchProgram,ClassicChat}"; Flags: nowait postinstall skipifsilent; Check: IsNormalInstall

[Code]
const
  RuntimeKey = 'Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}';

function IsNormalInstall(): Boolean;
begin
  Result := ExpandConstant('{param:ClassicChatTestId|}') = '';
end;

function GetAppId(Param: String): String;
begin
  Result := 'io.github.stack1245.classicchat';
  if not IsNormalInstall() then
    Result := Result + '.test.' + ExpandConstant('{param:ClassicChatTestId|}');
end;

function HasRuntime(Root: Integer): Boolean;
var
  Version: String;
begin
  Result := RegQueryStringValue(Root, RuntimeKey, 'pv', Version)
    and (Version <> '') and (Version <> '0.0.0.0');
end;

function InitializeSetup(): Boolean;
begin
  Result := HasRuntime(HKLM32) or HasRuntime(HKCU);
  if not Result then
    if ActiveLanguage = 'korean' then
      SuppressibleMsgBox('Microsoft Edge WebView2 런타임을 설치한 후 ClassicChat 설치를 다시 실행하십시오.' + #13#10 + 'https://developer.microsoft.com/microsoft-edge/webview2/', mbError, MB_OK, IDOK)
    else
      SuppressibleMsgBox('Install Microsoft Edge WebView2 Runtime from https://developer.microsoft.com/microsoft-edge/webview2/ and then run ClassicChat Setup again.', mbError, MB_OK, IDOK);
end;
