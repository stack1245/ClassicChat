# Only for the ephemeral windows-11-arm image. Never change a local desktop.
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true' -or
    $env:RUNNER_ARCH -ne 'ARM64' -or $env:GITHUB_WORKFLOW -ne 'ARM64 candidate package') {
    throw 'Expected disposable ARM64 package job'
}
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class HostedWindow {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd,out RECT rect);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags,uint x,uint y,uint data,UIntPtr extra);
    public struct RECT { public int left,top,right,bottom; }
}
'@
$hwnd = [HostedWindow]::GetForegroundWindow()
[uint32]$owner = 0
[void][HostedWindow]::GetWindowThreadProcessId($hwnd,[ref]$owner)
if (!$owner -or (Get-Process -Id $owner).ProcessName -ne 'WWAHost') { return }
$bounds = [HostedWindow+RECT]::new()
if (![HostedWindow]::GetWindowRect($hwnd,[ref]$bounds) -or
    $bounds.left -ne 0 -or $bounds.top -ne 0 -or $bounds.right -ne 1024 -or $bounds.bottom -ne 768) { return }
$bitmap = [Drawing.Bitmap]::new(1024,768)
$graphics = [Drawing.Graphics]::FromImage($bitmap)
function Read-SetupScreen {
    if ([HostedWindow]::GetForegroundWindow() -ne $hwnd) { throw 'Host focus changed' }
    $graphics.CopyFromScreen(0,0,0,0,$bitmap.Size)
}
function Get-SetupMask($left,$top,$right,$bottom) {
    $mask = [Text.StringBuilder]::new()
    foreach ($y in $top..$bottom) {
        foreach ($x in $left..$right) { [void]$mask.Append([int]($bitmap.GetPixel($x,$y).G -lt 160)) }
    }
    [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes($mask.ToString())))
}
function Invoke-SetupClick($x,$y) {
    if ([HostedWindow]::GetForegroundWindow() -ne $hwnd -or ![HostedWindow]::SetCursorPos($x,$y)) { throw 'Host unavailable' }
    Start-Sleep -Milliseconds 150
    [HostedWindow]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
    [HostedWindow]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
    Start-Sleep -Milliseconds 500
}
try {
    Read-SetupScreen
    if ((Get-SetupMask 545 106 900 162) -cne 'RB0VlE6Gxj6CXq+/lclZnOSiv1dgAJ/H87ZdpKBUDLU=' -or
        (Get-SetupMask 803 636 930 675) -cne '5Lj7ydflLhFeQTxDE7aJWimTjIjo+GBsDN1SXna4XXM=') { return }
    Write-Host 'Recognized Windows privacy choices on disposable desktop'
    foreach ($y in 375,478,598) {
        if ($bitmap.GetPixel(558,$y).B -gt 170 -and $bitmap.GetPixel(558,$y).R -lt 40) {
            Invoke-SetupClick 570 $y
        }
    }
    Invoke-SetupClick 866 656
    Start-Sleep 2
    Read-SetupScreen
    $bitmap.Save((Join-Path $env:RUNNER_TEMP 'host.png'),[Drawing.Imaging.ImageFormat]::Png)
} finally { $graphics.Dispose(); $bitmap.Dispose() }
