using namespace System.Windows.Automation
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
function Test-Editor($title, $expected, [switch]$WriteDraft, [switch]$SelectSuffix) {
    $filter = [AndCondition]::new(
        [PropertyCondition]::new([AutomationElement]::ProcessIdProperty,$Owner.Id),
        [PropertyCondition]::new([AutomationElement]::NameProperty,$title))
    $edit = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Edit)
    $inputs = @()
    for ($i=0;$i -lt 80;$i++) {
        Start-Sleep -Milliseconds 500
        try {
            $window = [AutomationElement]::RootElement.FindFirst([TreeScope]::Children,$filter)
            if (!$window -or $window.Current.IsOffscreen) { continue }
            $inputs = @($window.FindAll([TreeScope]::Descendants,$edit) | Where-Object {
                !$_.Current.IsOffscreen -and !$_.Current.IsPassword -and $_.Current.IsEnabled
            })
            if ($inputs.Count -ne 1 -or $inputs[0].Current.Name -match 'email|phone|Apple ID|Apple Account') { continue }
            $point = $inputs[0].Current.BoundingRectangle.TopLeft
            if ($inputs[0].TryGetClickablePoint([ref]$point)) { break }
        } catch [ElementNotAvailableException] { continue }
    }
    if ($i -eq 80) {
        if ($window) {
            $docs = $window.FindAll([TreeScope]::Descendants,[PropertyCondition]::new(
                [AutomationElement]::ControlTypeProperty,[ControlType]::Document))
            $chat = @($docs | Where-Object { $_.Current.Name -match 'ChatGPT' }).Count
            $interstitial = @($docs | Where-Object { $_.Current.Name -match 'Just a moment|Access denied|Attention Required' }).Count
            $offline = $window.FindFirst([TreeScope]::Descendants,[PropertyCondition]::new(
                [AutomationElement]::NameProperty,'Unable to connect'))
            Write-Host "::error::Access interstitials=$interstitial offline=$($null -ne $offline)"
            Write-Host "::error::Window visible=$(!$window.Current.IsOffscreen) documents=$($docs.Count) chatDocuments=$chat"
        }
        Write-Host "::error::No unique draft editor in $title write=$WriteDraft visibleInputs=$($inputs.Count)"
        throw "No unique editor in $title"
    }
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
    if ($env:CHECK_LOGIN_CANCEL -eq 'true') {
        $pattern = $inputs[0].GetCurrentPattern([TextPattern]::Pattern)
        $editorText = $pattern.DocumentRange.GetText(-1).TrimEnd([char[]]"`r`n")
        if ($editorText -cne $expected) {
            Write-Host "::error::Editor mismatch in $title write=$WriteDraft length=$($editorText.Length)"
            throw 'Unexpected login draft in editor'
        }
    }
    Set-Clipboard -Value 'reset'
    if (!$inputs[0].Current.HasKeyboardFocus) { throw "Lost editor focus before copy in $title" }
    [System.Windows.Forms.SendKeys]::SendWait('^a')
    if ($env:CHECK_LOGIN_CANCEL -eq 'true') {
        for ($n=0;$n -lt 20;$n++) {
            Start-Sleep -Milliseconds 150
            $selection = $pattern.GetSelection()
            if ($selection.Count -eq 1 -and $selection[0].GetText(-1).TrimEnd([char[]]"`r`n") -ceq $expected) { break }
        }
        if ($n -eq 20) { throw "Draft selection not confirmed in $title" }
    } else { Start-Sleep -Milliseconds 400 }
    if (!$inputs[0].Current.HasKeyboardFocus) { throw "Lost selection focus in $title" }
    [System.Windows.Forms.SendKeys]::SendWait('^c')
    for ($n=0;$n -lt 30;$n++) {
        Start-Sleep -Milliseconds 200
        $actual = Get-Clipboard -Raw
        if ($actual -cne 'reset') { break }
    }
    if ($actual -cne $expected) {
        Write-Host "::error::Draft copy mismatch in $title write=$WriteDraft length=$($actual.Length) reset=$($actual -ceq 'reset')"
        throw 'Unexpected clipboard result'
    }
    Write-Host "PASS draft $title write=$WriteDraft"
    if ($SelectSuffix) {
        if (!$inputs[0].Current.HasKeyboardFocus) { throw 'Focus lost before selection' }
        [System.Windows.Forms.SendKeys]::SendWait('^{END}')
        [System.Windows.Forms.SendKeys]::SendWait('+{LEFT 3}')
        Start-Sleep -Milliseconds 400
        return $inputs[0]
    }
}
function Test-DraftSelection($editor, $expected) {
    $text = $editor.GetCurrentPattern([TextPattern]::Pattern)
    $ranges = $text.GetSelection()
    if ($ranges.Count -ne 1 -or $ranges[0].GetText(-1) -cne $expected) {
        throw 'Unexpected companion draft selection'
    }
}
