using namespace System.Windows.Automation
param([Parameter(Mandatory)][System.Diagnostics.Process]$Owner)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') { throw 'Hosted desktop only' }
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Windows.Forms
Add-Type @'
using System.Runtime.InteropServices;
public static class DraftMouse {
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern System.IntPtr FindWindow(string cls,string title);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(System.IntPtr hwnd,out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(System.IntPtr hwnd);
  public static bool MiniVisible(int owner) {
      var hwnd = FindWindow(null,"Mini Chat");
      uint pid;
      return IsWindowVisible(hwnd) && GetWindowThreadProcessId(hwnd,out pid) != 0 && pid == owner;
  }
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags,uint x,uint y,uint data,System.UIntPtr info);
}
'@
$exe = $Owner.Path
function Invoke-InstanceCommand($command) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process $exe -ArgumentList $command -WindowStyle Hidden -PassThru
    if ($command -eq '--open-companion') {
        $shown = $null
        $returned = $null
        while ($clock.ElapsedMilliseconds -lt 20000) {
            if ($null -eq $returned -and $p.HasExited) { $returned = $clock.ElapsedMilliseconds }
            if ($null -eq $shown -and [DraftMouse]::MiniVisible($Owner.Id)) { $shown = $clock.ElapsedMilliseconds }
            if ($null -ne $returned -and $null -ne $shown) { break }
            Start-Sleep -Milliseconds 50
        }
        Write-Host "Companion senderMs=$returned visibleMs=$shown"
        if ($null -eq $returned -or $returned -gt 10000 -or $null -eq $shown -or $p.ExitCode) {
            throw 'Failed companion dispatch or display'
        }
        return
    }
    if (!$p.WaitForExit(45000) -or $p.ExitCode) { throw "Failed $command" }
}
function Test-Editor($title, $expected, [switch]$WriteDraft) {
    $filter = [AndCondition]::new(
        [PropertyCondition]::new([AutomationElement]::ProcessIdProperty,$Owner.Id),
        [PropertyCondition]::new([AutomationElement]::NameProperty,$title))
    $edit = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Edit)
    for ($i=0;$i -lt 40;$i++) {
        Start-Sleep -Milliseconds 500
        $window = [AutomationElement]::RootElement.FindFirst([TreeScope]::Children,$filter)
        if (!$window -or $window.Current.IsOffscreen) { continue }
        $inputs = @($window.FindAll([TreeScope]::Descendants,$edit) | Where-Object {
            !$_.Current.IsOffscreen -and !$_.Current.IsPassword -and $_.Current.IsEnabled
        })
        if ($inputs.Count -eq 1) { break }
    }
    if ($i -eq 40) { throw "No unique editor in $title" }
    $point = $inputs[0].GetClickablePoint()
    if (![DraftMouse]::SetCursorPos($point.X,$point.Y)) { throw 'Cursor unavailable' }
    Start-Sleep -Milliseconds 200
    [DraftMouse]::mouse_event(2,0,0,0,0)
    [DraftMouse]::mouse_event(4,0,0,0,0)
    Start-Sleep -Milliseconds 500
    if (!$inputs[0].Current.HasKeyboardFocus) { throw "No editor focus in $title" }
    if ($WriteDraft) {
        Set-Clipboard -Value $expected
        [System.Windows.Forms.SendKeys]::SendWait('^a')
        Start-Sleep -Milliseconds 400
        [System.Windows.Forms.SendKeys]::SendWait('^v')
        Start-Sleep -Seconds 2
    }
    Set-Clipboard -Value 'reset'
    [System.Windows.Forms.SendKeys]::SendWait('^a')
    Start-Sleep -Milliseconds 400
    [System.Windows.Forms.SendKeys]::SendWait('^c')
    for ($n=0;$n -lt 30;$n++) {
        Start-Sleep -Milliseconds 200
        $actual = Get-Clipboard -Raw
        if ($actual -cne 'reset') { break }
    }
    if ($actual -cne $expected) { throw "Draft mismatch in $title length=$($actual.Length) reset=$($actual -ceq 'reset')" }
    Write-Host "PASS draft $title write=$WriteDraft"
}
Start-Sleep -Seconds 10
Test-Editor ClassicChat 'main draft 123' -WriteDraft
Invoke-InstanceCommand '--open-companion'
Start-Sleep -Seconds 8
Test-Editor 'Mini Chat' 'mini draft 456' -WriteDraft
[System.Windows.Forms.SendKeys]::SendWait('% ')
Start-Sleep -Seconds 2
Test-Editor ClassicChat 'main draft 123'
[System.Windows.Forms.SendKeys]::SendWait('% ')
Start-Sleep -Seconds 2
Test-Editor 'Mini Chat' 'mini draft 456'
Invoke-InstanceCommand '--quit'
if (!$Owner.WaitForExit(15000)) { throw 'Quit failed' }
Set-Clipboard -Value 'reset'
$Owner = Start-Process $exe -WindowStyle Hidden -PassThru
try {
    Start-Sleep -Seconds 10
    Test-Editor ClassicChat 'mini draft 456'
    Invoke-InstanceCommand '--open-companion'
    Start-Sleep -Seconds 8
    Test-Editor 'Mini Chat' 'mini draft 456'
    Invoke-InstanceCommand '--open-companion'
    Start-Sleep -Seconds 1
    Test-Editor 'Mini Chat' 'mini draft 456'
    Invoke-InstanceCommand '--quit'
    if (!$Owner.WaitForExit(15000)) { throw 'Restarted process did not quit' }
    Write-Host 'PASS draft restored in both windows after restart'
} finally {
    if (!$Owner.HasExited) { Stop-Process -InputObject $Owner; $Owner.WaitForExit() }
}
