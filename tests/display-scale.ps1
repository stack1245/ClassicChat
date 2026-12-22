using namespace System.Windows.Automation
param([ValidateSet(125,150,175)][int]$Scale, [switch]$ResolutionOnly)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') { throw 'Hosted desktop only' }
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
if ($ResolutionOnly -or $Scale -ge 150) {
    Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class TestDisplay {
    [StructLayout(LayoutKind.Explicit, Size=220)]
    struct Mode {
        [FieldOffset(68)] public ushort size;
        [FieldOffset(172)] public uint width;
        [FieldOffset(176)] public uint height;
    }
    [DllImport("user32.dll")] static extern bool EnumDisplaySettingsW(IntPtr device, int index, ref Mode mode);
    [DllImport("user32.dll")] static extern int ChangeDisplaySettingsW(ref Mode mode, uint flags);
    public static void SelectResolution(uint width,uint height) {
        var mode = new Mode { size=220 };
        for(int i=0;EnumDisplaySettingsW(IntPtr.Zero,i,ref mode);i++){
            if (mode.width==width && mode.height==height && ChangeDisplaySettingsW(ref mode,2)==0
                && ChangeDisplaySettingsW(ref mode,0)==0) return;
        }
        throw new Exception($"{width}x{height} unavailable");
    }
}
'@
    [TestDisplay]::SelectResolution(1920,1080)
    Start-Sleep 3
}
if ($ResolutionOnly) { return }
Start-Process 'ms-settings:display' -WindowStyle Hidden
$condition = [PropertyCondition]::new([AutomationElement]::NameProperty,'Settings')
$combo = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::ComboBox)
for ($attempt=0;$attempt -lt 30;$attempt++) {
    Start-Sleep -Milliseconds 700
    $settings = [AutomationElement]::RootElement.FindFirst([TreeScope]::Children,$condition)
    if (!$settings) { continue }
    $boxes = @($settings.FindAll([TreeScope]::Descendants,$combo))
    $picker = $boxes | Where-Object {
        $_.Current.Name -match '^Scale$|Change the size of text' -or $_.Current.AutomationId -match 'Dpi|Scale'
    } | Select-Object -First 1
    if ($picker) { break }
}
if (!$picker) {
    foreach ($box in $boxes) { Write-Host "Combo $($box.Current.Name) $($box.Current.AutomationId)" }
    throw 'Missing display scale picker'
}
$picker.GetCurrentPattern([ExpandCollapsePattern]::Pattern).Expand()
Start-Sleep 1
$list = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::ListItem)
$items = @($settings.FindAll([TreeScope]::Descendants,$list) | Where-Object { $_.Current.Name -match '^\d+%' })
foreach ($item in $items) { Write-Host "Scale option $($item.Current.Name)" }
$choice = @($items | Where-Object { $_.Current.Name -like "$Scale%*" })
if ($choice.Count -ne 1) { throw "Missing unique $Scale% option" }
$choice[0].GetCurrentPattern([SelectionItemPattern]::Pattern).Select()
Start-Sleep 4
$settings.GetCurrentPattern([WindowPattern]::Pattern).Close()
