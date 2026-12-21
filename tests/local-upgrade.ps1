# Test local x64 packages only. The original 0.1.0 installer has a fixed AppId.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CandidateSHA256)
$ErrorActionPreference = 'Stop'
$old = Get-Item "$PSScriptRoot/../dist/ClassicChat-0.1.0-x64.exe"
$new = Get-Item "$PSScriptRoot/../dist/ClassicChat-1.0.0-x64.exe"
if ((Get-FileHash $old).Hash -ne '02785D1719F5A660492637A53155DC225E88BDFD5F36162F5C0E95DE1D00E633' -or
    (Get-FileHash $new).Hash -ne $CandidateSHA256) { throw 'Unexpected installer digest' }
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
    if ((Confirm-UpgradePath) -ne '0.1.0' -or !(Test-Path $shortcut)) { throw 'Original install failed' }
    $original = (Get-FileHash $exe).Hash
    Write-Output 'PASS original package and Start menu shortcut'
    Invoke-TestPackage $new.FullName '/TASKS="!desktopicon"'
    if ((Confirm-UpgradePath) -ne '1.0.0') { throw 'Upgrade registration failed' }
    $hash = (Get-FileHash $exe).Hash
    if ($hash -eq $original -or $hash -ne (Get-FileHash "$PSScriptRoot/../src-tauri/target/release/classicchat.exe").Hash) { throw 'Unexpected installed binary' }
    if (!(Test-Path $shortcut) -or (Test-Path $desktop) -or (Test-Path $startup)) { throw 'Unexpected shortcuts' }
    $shell = New-Object -ComObject Shell.Application
    $link = $shell.NameSpace((Split-Path $shortcut)).ParseName((Split-Path $shortcut -Leaf))
    if ($link.ExtendedProperty('System.AppUserModel.ID') -ne 'io.github.stack1245.classicchat') {
        throw 'Start menu shortcut has the wrong taskbar identity'
    }
    Write-Output 'PASS Start menu AppUserModelID'
    Write-Output 'PASS in-place upgrade, registration, shortcuts and installed binary'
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
Write-Output 'PASS preserved profile and clean uninstall'
