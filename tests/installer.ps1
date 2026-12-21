[CmdletBinding(DefaultParameterSetName='Build')]
param(
    [string]$Installer = "$PSScriptRoot\..\dist\ClassicChat-1.0.0-x64.exe",
    [Parameter(Mandatory,ParameterSetName='Package')]
    [ValidatePattern('^[a-fA-F0-9]{64}$')]
    [string]$PackageHash,
    [Parameter(ParameterSetName='Build')]
    [string]$Binary = "$PSScriptRoot\..\src-tauri\target\release\classicchat.exe"
)
$ErrorActionPreference = 'Stop'
$setup = Get-Item -LiteralPath $Installer
if ($setup.VersionInfo.FileDescription.TrimEnd() -ne 'ClassicChat Setup 1.0.0') {
    throw 'Expected the 1.0.0 installer with isolated test AppId support.'
}
# Inno Setup itself may use another architecture. Check the installed payload.
$machine = switch -Wildcard ($setup.Name) {
    '*-arm64.exe' { 0xaa64 }
    '*-x64.exe' { 0x8664 }
    default { throw 'Unknown installer architecture' }
}
function Confirm-DesktopBinary([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).Path)
    $header = [BitConverter]::ToInt32($bytes,60)
    if ([BitConverter]::ToUInt32($bytes,$header) -ne 0x4550 -or
        [BitConverter]::ToUInt16($bytes,$header+4) -ne $machine) { throw 'Unexpected PE machine' }
    $optional = $header+24
    if ([BitConverter]::ToUInt16($bytes,$optional) -ne 0x20b -or
        [BitConverter]::ToUInt16($bytes,$optional+68) -ne 2) { throw 'Expected a 64-bit GUI application' }
    foreach ($offset in 40,48) {
        $major = [BitConverter]::ToUInt16($bytes,$optional+$offset)
        $minor = [BitConverter]::ToUInt16($bytes,$optional+$offset+2)
        if ($major -gt 10 -or ($major -eq 10 -and $minor -gt 0)) { throw 'PE version excludes Windows 10' }
        Write-Output "PE optional header +$offset version $major.$minor"
    }
}
if ($PSCmdlet.ParameterSetName -eq 'Package') {
    if ((Get-FileHash $setup.FullName).Hash -ne $PackageHash) { throw 'Wrong package digest' }
    Write-Output "Verified package SHA256 $PackageHash"
} else {
    $expected = (Get-FileHash -LiteralPath $Binary).Hash
}
$id = [guid]::NewGuid().ToString('N').Substring(0,10)
$dir = Join-Path ([IO.Path]::GetTempPath()) "ClassicChat Test $id"
$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\io.github.stack1245.classicchat.test.${id}_is1"
if ((Test-Path -LiteralPath $dir) -or (Test-Path -LiteralPath $key)) {
    throw 'Test location already exists.'
}
function Invoke-ClassicChatSetup([string]$File, [string]$Options) {
    $process = Start-Process -FilePath $File -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART $Options" -WindowStyle Hidden -PassThru -Wait
    if ($process.ExitCode -ne 0) { throw "$File exited with $($process.ExitCode)" }
}

$uninstall = Join-Path $dir 'unins000.exe'
Write-Output "Testing $dir"
try {
    Invoke-ClassicChatSetup $setup.FullName "/ClassicChatTestId=$id /NOCLOSEAPPLICATIONS /DIR=`"$dir`""
    Confirm-DesktopBinary (Join-Path $dir 'classicchat.exe')
    if ($PSCmdlet.ParameterSetName -eq 'Package' -and $env:RUNNER_ENVIRONMENT -eq 'github-hosted') {
        $exe = Join-Path $dir 'classicchat.exe'
        $config = Join-Path $env:APPDATA 'io.github.stack1245.classicchat/settings.json'
        if (Test-Path $config) { throw 'Expected a clean runner' }
        $env:WEBVIEW2_USER_DATA_FOLDER = Join-Path $env:RUNNER_TEMP "Webview-$id"
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
        $listener.Start()
        try { $port = $listener.LocalEndpoint.Port } finally { $listener.Stop() }
        $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = "--remote-debugging-port=$port --remote-debugging-address=127.0.0.1"
        $app = Start-Process $exe -WindowStyle Hidden -PassThru
        try {
            for ($attempt=0; $attempt -lt 60; $attempt++) {
                Start-Sleep -Milliseconds 500
                $app.Refresh()
                if ($app.HasExited) { throw 'Application exited early' }
                if ($app.MainWindowTitle -eq 'ClassicChat') { break }
            }
            if ($app.MainWindowTitle -ne 'ClassicChat' -or !$app.Responding) { throw 'No responsive window' }
            if ((Get-Content $config -Raw | ConvertFrom-Json).launcherTarget -ne 'mini') { throw 'Wrong target' }
            Write-Output 'Installed application launched and initialized mini as the default target'
            for ($attempt=0; $attempt -lt 60; $attempt++) {
                try {
                    $info = Invoke-RestMethod "http://127.0.0.1:$port/json/version" -TimeoutSec 2
                    if ($info.Browser) { break }
                } catch { Start-Sleep -Milliseconds 500 }
            }
            if (!$info.Browser) { throw 'Test WebView did not start' }
            node "$PSScriptRoot/webview.js" $port $id external
            if ($LASTEXITCODE) { throw 'External navigation check failed' }
        } finally {
            if (!$app.HasExited) { Stop-Process -InputObject $app; $app.WaitForExit() }
        }
    }
    $registration = Get-ItemProperty -LiteralPath $key
    if ($registration.DisplayVersion -ne '1.0.0' -or $registration.InstallLocation.TrimEnd('\') -ne $dir) {
        throw 'Incorrect uninstall registration.'
    }
    if ($PSCmdlet.ParameterSetName -eq 'Build' -and (Get-FileHash -LiteralPath (Join-Path $dir 'classicchat.exe')).Hash -ne $expected) {
        throw 'Installed executable differs from the release build.'
    }
} finally {
    if (Test-Path -LiteralPath $uninstall -PathType Leaf) {
        Invoke-ClassicChatSetup $uninstall ''
    }
}
for ($i = 0; $i -lt 50 -and (Test-Path -LiteralPath $dir); $i++) {
    Start-Sleep -Milliseconds 200
}
if ((Test-Path -LiteralPath $dir) -or (Test-Path -LiteralPath $key)) {
    throw 'Uninstall left files or registry data behind.'
}
Write-Output 'ClassicChat 1.0.0 install, hash, registration and uninstall checks passed.'
