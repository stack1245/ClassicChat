# Only for the ephemeral windows-11-arm image. Never change a local desktop.
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true' -or
    $env:RUNNER_ARCH -ne 'ARM64' -or $env:GITHUB_WORKFLOW -notin 'ARM64 candidate package','Windows companion restart','Windows candidate menus','Windows candidate login','Windows native interaction','Cross-platform candidate','Cross-platform candidate upgrades') {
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
for ($attempt=0;$attempt -lt 20;$attempt++) {
    $hwnd = [HostedWindow]::GetForegroundWindow()
    [uint32]$owner = 0
    [void][HostedWindow]::GetWindowThreadProcessId($hwnd,[ref]$owner)
    if ($owner -and (Get-Process -Id $owner -ErrorAction Ignore).ProcessName -eq 'WWAHost') { break }
    Start-Sleep 1
}
if ($attempt -eq 20) { Write-Host 'No setup host observed'; return }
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
function Test-SetupHeading {
    # Compare visible text with the confirmed English 1024x768 setup screen.
    $reference = [Convert]::FromBase64String((Get-Content "$PSScriptRoot/arm-setup-heading.txt" -Raw))
    $difference = 0
    $ink = 0
    foreach ($x in 545..900) {
        $count = 0
        foreach ($y in 106..162) {
            if ($bitmap.GetPixel($x,$y).G -lt 160) { $count++ }
        }
        $difference += [Math]::Abs($count - $reference[$x-545])
        $ink += $reference[$x-545]
    }
    Write-Host "Heading deviation $difference/$ink"
    return $ink -gt 0 -and $difference -le 0.03*$ink
}
function Invoke-SetupClick($x,$y) {
    if ([HostedWindow]::GetForegroundWindow() -ne $hwnd -or ![HostedWindow]::SetCursorPos($x,$y)) { throw 'Host unavailable' }
    Start-Sleep -Milliseconds 150
    [HostedWindow]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
    [HostedWindow]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
    Start-Sleep -Milliseconds 500
}
function Disable-OptionalChoices {
    for ($attempt=0; $attempt -lt 5; $attempt++) {
        [void][HostedWindow]::SetCursorPos(400,400)
        Start-Sleep -Milliseconds 300
        Read-SetupScreen
        $enabled = @(foreach ($y in 262..608) {
            $color = $bitmap.GetPixel(558,$y)
            if ($color.B -gt 170 -and $color.R -lt 40 -and $color.G -gt 70) { $y }
        })
        if (!$enabled.Count) { return }
        $row = $enabled[0]+9
        if ($row -gt 608 -or $bitmap.GetPixel(570,$row).R -gt 40) { break }
        Invoke-SetupClick 570 $row
    }
    throw 'Unexpected privacy toggle layout'
}
try {
    for ($attempt=0;$attempt -lt 15;$attempt++) {
        Start-Sleep 1
        Read-SetupScreen
        $next = Get-SetupMask 803 636 930 675
        if ((Test-SetupHeading) -and
            $next -ceq '5Lj7ydflLhFeQTxDE7aJWimTjIjo+GBsDN1SXna4XXM=') { break }
    }
    if ($attempt -eq 15) { throw "Unrecognized setup screen, no choices made" }
    Write-Host 'Recognized Windows privacy choices on disposable desktop'
    Disable-OptionalChoices
    Invoke-SetupClick 866 656
    Start-Sleep 2
    Read-SetupScreen
    if (!(Test-SetupHeading) -or
        (Get-SetupMask 803 636 930 675) -cne 'srV+qpr8s/JeL9K4Y4w6hCJ0l4K4ECVe4d1nppLQ+l4=') { throw 'Unknown final setup screen' }
    Disable-OptionalChoices
    Write-Host 'Optional choices disabled on the disposable desktop'
    Invoke-SetupClick 866 656
    Start-Sleep 10
    for ($i=0; $i -lt 3; $i++) {
        $front = [HostedWindow]::GetForegroundWindow()
        [void][HostedWindow]::GetWindowThreadProcessId($front,[ref]$owner)
        if (!$owner) { break }
        $name = (Get-Process -Id $owner).ProcessName
        Write-Host "Post-setup foreground $name"
        if ($name -notin 'SearchHost','StartMenuExperienceHost') { break }
        $keys = New-Object -ComObject WScript.Shell
        if ([HostedWindow]::GetForegroundWindow() -eq $front) { $keys.SendKeys('{ESC}') }
        Start-Sleep 2
    }
} finally { $graphics.Dispose(); $bitmap.Dispose() }
