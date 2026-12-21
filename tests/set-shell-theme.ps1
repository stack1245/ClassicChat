param([ValidateSet(0,1)][int]$Mode,[switch]$SystemOnly)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Hosted desktop required' }
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
if (!(Test-Path $key)) { New-Item $key -Force | Out-Null }
$properties = @('SystemUsesLightTheme')
if (!$SystemOnly) { $properties += 'AppsUseLightTheme' }
foreach ($property in $properties) {
  New-ItemProperty $key -Name $property -Value $Mode -PropertyType DWord -Force | Out-Null
}
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class ThemeNotification {
    [DllImport("user32.dll",CharSet=CharSet.Unicode)]
    public static extern IntPtr SendMessageTimeout(IntPtr hwnd,uint msg,IntPtr w,string l,uint flags,uint timeout,out IntPtr result);
}
'@
$result = [IntPtr]::Zero
[void][ThemeNotification]::SendMessageTimeout([IntPtr]65535,26,[IntPtr]::Zero,'ImmersiveColorSet',2,1000,[ref]$result)
Start-Sleep 3
