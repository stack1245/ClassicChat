# The original 0.1.0 installer has a fixed AppId and only shipped for x64 on Windows.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CandidateSHA256,[switch]$TestProfile,[switch]$Arm64Reinstall,[switch]$CheckProfileId)
$ErrorActionPreference = 'Stop'
if ($Arm64Reinstall) {
    if (!$TestProfile -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64') { throw 'Expected ARM64 test host' }
    $new = Get-Item "$PSScriptRoot/../dist/ClassicChat-1.0.0-arm64.exe"
    $old = $new
    $baseline = '1.0.0'
} else {
    $old = Get-Item "$PSScriptRoot/../dist/ClassicChat-0.1.0-x64.exe"
    $new = Get-Item "$PSScriptRoot/../dist/ClassicChat-1.0.0-x64.exe"
    $baseline = '0.1.0'
    if ((Get-FileHash $old).Hash -ne '02785D1719F5A660492637A53155DC225E88BDFD5F36162F5C0E95DE1D00E633') { throw 'Unexpected baseline' }
}
if ((Get-FileHash $new).Hash -ne $CandidateSHA256) { throw 'Unexpected installer digest' }
Write-Output "Testing $baseline to 1.0.0 candidate $CandidateSHA256"
$dir = Join-Path ([IO.Path]::GetTempPath()) ('ClassicChatUpgrade-' + [guid]::NewGuid().ToString('N'))
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\io.github.stack1245.classicchat_is1'
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'ClassicChat.lnk'
$desktop = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'ClassicChat.lnk'
$settings = Join-Path $env:APPDATA 'io.github.stack1245.classicchat/settings.json'
$startup = Join-Path ([Environment]::GetFolderPath("Startup")) "ClassicChat.lnk"
$existing = @($key,$shortcut,$desktop,$startup,$dir,"$env:LOCALAPPDATA/Programs/ClassicChat",
    $key.Replace('HKCU:','HKLM:'),$key.Replace('HKCU:\Software','HKLM:\Software\WOW6432Node'))
foreach ($path in $existing) {
    if (Test-Path -LiteralPath $path) { throw "Existing installation or shortcut at $path" }
}
if (Get-Process classicchat -ErrorAction Ignore) { throw 'Application in use' }
$before = if (Test-Path $settings) { (Get-FileHash $settings).Hash }
$profileDir = Split-Path $settings
$bounds = Join-Path $profileDir '.window-state.json'
if ($TestProfile -and ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or
    $env:GITHUB_ACTIONS -ne 'true' -or (Test-Path $profileDir))) {
    throw 'Profile fixtures require an empty GitHub-hosted desktop'
}
$idPath = Join-Path $env:LOCALAPPDATA 'io.github.stack1245.classicchat/device-id'
if ($CheckProfileId -and (!$TestProfile -or (Test-Path $idPath))) { throw 'Expected fresh test profile' }
function Invoke-TestPackage([string]$File, [string]$Options) {
    $result = Start-Process -FilePath $File -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCLOSEAPPLICATIONS $Options" -WindowStyle Hidden -Wait -PassThru
    if ($result.ExitCode) { throw "Package failed with code $($result.ExitCode)" }
}
function Confirm-UpgradePath {
    $entry = Get-ItemProperty -LiteralPath $key
    if ($entry.InstallLocation.TrimEnd('\') -ne $dir -or (Get-Item -LiteralPath $dir).LinkType) { throw 'Unexpected install location' }
    return $entry.DisplayVersion
}
$exe = Join-Path $dir 'classicchat.exe'
$uninstaller = Join-Path $dir 'unins000.exe'
try {
    Invoke-TestPackage $old.FullName "/DIR=`"$dir`""
    if ((Confirm-UpgradePath) -ne $baseline -or !(Test-Path $shortcut)) { throw 'Original install failed' }
    $original = (Get-FileHash $exe).Hash
    Write-Output 'PASS original package and Start menu shortcut'
    if ($TestProfile) {
        $null = New-Item -ItemType Directory -Path $profileDir
        @{
            version=1; shortcut='Ctrl+Alt+F10'; shortcutEnabled=$false; launcherTarget='main'
            alwaysOnTop=$true; closeToTray=$true; startHidden=$false; classicMode=$true
        } | ConvertTo-Json | Set-Content $settings
        @{main=@{
            x=76; y=58; width=718; height=451; prev_x=76; prev_y=58
            maximized=$false; visible=$true; decorated=$true; fullscreen=$false
        }} | ConvertTo-Json | Set-Content $bounds
        $before = (Get-FileHash $settings).Hash
        $oldBounds = (Get-FileHash $bounds).Hash
    }
    Invoke-TestPackage $new.FullName '/TASKS="!desktopicon"'
    if ((Confirm-UpgradePath) -ne '1.0.0') { throw 'Upgrade registration failed' }
    $hash = (Get-FileHash $exe).Hash
    if ($Arm64Reinstall) {
        if ($hash -ne $original) { throw 'Reinstall changed the ARM64 binary' }
    } elseif ($hash -eq $original -or $hash -ne (Get-FileHash "$PSScriptRoot/../src-tauri/target/release/classicchat.exe").Hash) { throw 'Unexpected installed binary' }
    if (!(Test-Path $shortcut) -or (Test-Path $desktop) -or (Test-Path $startup)) { throw 'Unexpected shortcuts' }
    $shell = New-Object -ComObject Shell.Application
    $link = $shell.NameSpace((Split-Path $shortcut)).ParseName((Split-Path $shortcut -Leaf))
    if ($link.ExtendedProperty('System.AppUserModel.ID') -ne 'io.github.stack1245.classicchat') {
        throw 'Start menu shortcut has the wrong taskbar identity'
    }
    Write-Output 'PASS Start menu AppUserModelID'
    Write-Output "PASS $baseline to 1.0.0 registration, shortcuts and installed binary"
    if ($TestProfile) {
        if ((Get-FileHash $bounds).Hash -ne $oldBounds -or (Get-FileHash $settings).Hash -ne $before) {
            throw 'Installation changed the legacy profile'
        }
        Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class UpgradeWindow {
    public struct Rect { public int left,top,right,bottom; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr w,out Rect r);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr w,out Rect r);
    [DllImport("user32.dll")] static extern int GetWindowLongW(IntPtr w,int index);
    public static bool Restored(IntPtr w) {
        Rect frame,client;
        return w!=IntPtr.Zero && GetWindowRect(w,out frame) && GetClientRect(w,out client)
            && frame.left==76 && frame.top==58 && client.right==718 && client.bottom==451
            && (GetWindowLongW(w,-20)&8)!=0;
    }
}
'@
        function Test-InstalledProfile {
            $app = Start-Process $exe -WindowStyle Hidden -PassThru
            try {
                for ($i=0;$i -lt 80;$i++) {
                    Start-Sleep -Milliseconds 250
                    $app.Refresh()
                    if ($app.HasExited) { throw 'Upgraded app exited' }
                    if ([UpgradeWindow]::Restored($app.MainWindowHandle)) { break }
                }
                if ($i -eq 80) { throw 'Upgraded app did not restore location, size and always-on-top' }
                Write-Output 'PASS candidate restored main position, client size and always-on-top'
                if ($CheckProfileId) {
                    & "$PSScriptRoot/tray.ps1" -Owner $app -InfoOnly
                }
                $quit = Start-Process $exe -ArgumentList '--quit' -WindowStyle Hidden -PassThru
                if (!$quit.WaitForExit(15000) -or $quit.ExitCode -or !$app.WaitForExit(15000) -or $app.ExitCode) {
                    throw 'Upgraded app did not exit cleanly'
                }
            } finally {
                if (!$app.HasExited) { Stop-Process -InputObject $app; $app.WaitForExit() }
            }
        }
        if ($CheckProfileId -and (Test-Path $idPath)) { throw 'Installer created a profile ID' }
        Test-InstalledProfile
        if ($CheckProfileId) {
            $identifierDigest = (Get-FileHash $idPath).Hash
            Invoke-TestPackage $new.FullName '/TASKS="!desktopicon"'
            if ((Confirm-UpgradePath) -ne '1.0.0' -or (Get-FileHash $exe).Hash -ne $hash) {
                throw 'Unexpected reinstalled candidate'
            }
            Test-InstalledProfile
            if ((Get-FileHash $idPath).Hash -ne $identifierDigest) { throw 'Profile ID changed across reinstall' }
            Write-Host '::notice::Reinstalled app retained the same profile ID in both storage and clipboard'
        }
    }
} finally {
    if ((Test-Path $uninstaller) -and (Test-Path $key)) {
        [void](Confirm-UpgradePath)
        Invoke-TestPackage $uninstaller ''
    }
}
Start-Sleep 2
foreach ($path in $existing) { if (Test-Path $path) { throw "Remaining path $path" } }
$after = if (Test-Path $settings) { (Get-FileHash $settings).Hash }
if ($before -ne $after) { throw 'Settings changed' }
if ($TestProfile) {
    $saved = (Get-Content $bounds -Raw | ConvertFrom-Json).main
    if ($saved.x -ne 76 -or $saved.y -ne 58 -or $saved.width -ne 718 -or $saved.height -ne 451) {
        throw 'Window state changed after shutdown or removal'
    }
    Write-Output 'PASS legacy window bounds retained after removal'
}
Write-Output 'PASS preserved profile and clean uninstall'
