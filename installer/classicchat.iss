[Setup]
AppId=io.github.stack1245.classicchat
AppName=ClassicChat
AppVersion=0.1.0
DefaultDirName={localappdata}\Programs\ClassicChat
PrivilegesRequired=lowest
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0.22000
SetupIconFile=..\src-tauri\icons\icon.ico
UninstallDisplayIcon={app}\classicchat.exe
OutputDir=..\dist
OutputBaseFilename=ClassicChat-0.1.0-x64

[Files]
Source: "..\src-tauri\target\release\classicchat.exe"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\ClassicChat"; Filename: "{app}\classicchat.exe"

[Code]
const
  RuntimeKey = 'Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}';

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
    SuppressibleMsgBox('Install Microsoft Edge WebView2 Runtime from https://developer.microsoft.com/microsoft-edge/webview2/ and then run ClassicChat Setup again.', mbError, MB_OK, IDOK);
end;
