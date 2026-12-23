using namespace System.Windows.Automation
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') { throw 'Hosted desktop only' }
Add-Type -AssemblyName WindowsBase,UIAutomationClient,UIAutomationTypes,System.Windows.Forms
Add-Type @'
using System.Runtime.InteropServices;
public static class DraftMouse {
  [StructLayout(LayoutKind.Explicit, Size=40)]
  struct Input64 {
      [FieldOffset(0)] public uint type;
      [FieldOffset(8)] public ushort key;
      [FieldOffset(10)] public ushort scan;
      [FieldOffset(12)] public uint flags;
  }
  [DllImport("user32.dll")] static extern uint MapVirtualKeyW(uint key,uint mode);
  static Input64 Key(ushort key, bool up=false) {
      var scan=MapVirtualKeyW(key,0);
      if (scan==0 || scan>255) throw new System.InvalidOperationException("No keyboard scan code");
      return new Input64 {type=1, key=key, scan=(ushort)scan, flags=up ? 2u : 0u};
  }
  [DllImport("user32.dll")] static extern uint SendInput(uint count,Input64[] inputs,int size);
  [DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();
  [StructLayout(LayoutKind.Sequential)]
  struct GuiInfo {
      public int size,flags;
      public System.IntPtr active,focus,capture,menuOwner,moveSize,caret;
      public int left,top,right,bottom;
  }
  [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread,ref GuiInfo info);
  [DllImport("user32.dll")] static extern bool IsChild(System.IntPtr parent,System.IntPtr child);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(System.IntPtr hwnd,System.Text.StringBuilder name,int count);
  public static bool BrowserFocused(System.IntPtr window) {
      var info=new GuiInfo {size=Marshal.SizeOf<GuiInfo>()};
      if (!GetGUIThreadInfo(0,ref info) || info.active!=window || !IsChild(window,info.focus)) return false;
      var name=new System.Text.StringBuilder(128);
      return GetClassName(info.focus,name,name.Capacity)>0 && name.ToString().StartsWith("Chrome_");
  }
  [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
  [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
  [DllImport("user32.dll")] static extern System.IntPtr GetOpenClipboardWindow();
  public static bool KeysReleased(int key) {
      foreach (var vk in new int[] {0x10,0x11,0x12,0x5b,0x5c,key})
          if ((GetAsyncKeyState(vk) & 0x8000) != 0) return false;
      return true;
  }
  public static bool ClipboardBusy() {
      return GetOpenClipboardWindow() != System.IntPtr.Zero;
  }
  public static void CancelLogin(int owner,System.IntPtr window) {
      if (System.IntPtr.Size != 8 || window == System.IntPtr.Zero || window != GetForegroundWindow() ||
          GetWindowThreadProcessId(window,out uint pid) == 0 || pid != owner)
          throw new System.InvalidOperationException("Login window is not in the foreground");
      var inputs = new Input64[] {
          Key(0x1b), Key(0x1b,true)
      };
      if (SendInput(2,inputs,Marshal.SizeOf<Input64>()) != 2)
          throw new System.InvalidOperationException("Incomplete login cancellation input");
  }
  public static void DraftShortcut(int owner,System.IntPtr window,ushort key) {
      if (!TryDraftShortcut(owner,window,key))
          throw new System.InvalidOperationException("Draft window is not in the foreground");
  }
  // False guarantees no input was sent. Never replay partial input.
  public static bool TryDraftShortcut(int owner,System.IntPtr window,ushort key) {
      if (System.IntPtr.Size != 8 || (key != 0x41 && key != 0x43 && key != 0x56))
          throw new System.InvalidOperationException("Unsupported draft shortcut");
      var inputs = new Input64[] {
          Key(0x11), Key(key),
          Key(key,true), Key(0x11,true)
      };
      if (window == System.IntPtr.Zero || GetWindowThreadProcessId(window,out uint pid) == 0 || pid != owner)
          throw new System.InvalidOperationException("Unexpected draft window");
      if (!BrowserFocused(window) || window != GetForegroundWindow()) return false;
      if (SendInput(4,inputs,Marshal.SizeOf<Input64>()) != 4)
          throw new System.InvalidOperationException("Incomplete draft shortcut");
      return true;
  }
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
function Restore-LoginDraftAfterTerminal($Window,$Field,[string]$Expected) {
    # Only recover a known hosted terminal interruption. Never repair a draft
    # or redirect keys while another application has keyboard focus.
    if ($env:CHECK_LOGIN_CANCEL -ne 'true' -or $env:RUNNER_ARCH -ne 'ARM64' -or
        $Window.Current.ProcessId -ne $Owner.Id -or $Window.Current.IsOffscreen -or
        $Field.Current.IsPassword -or !$Field.Current.IsEnabled -or $Field.Current.IsOffscreen -or
        $Field.Current.Name -match 'email|phone|Apple ID|Apple Account') { return $false }
    $front = [DraftMouse]::GetForegroundWindow()
    [uint32]$frontId = 0
    [void][DraftMouse]::GetWindowThreadProcessId($front,[ref]$frontId)
    if ((Get-Process -Id $frontId -ErrorAction Ignore).ProcessName -ne 'WindowsTerminal') { return $false }
    $text = $Field.GetCurrentPattern([TextPattern]::Pattern).DocumentRange.GetText(-1).TrimEnd([char[]]"`r`n")
    if ($text -cne $Expected) { throw 'Login draft changed before foreground recovery' }
    if ([DraftMouse]::GetForegroundWindow() -ne $front) { return $false }
    Write-Host '::warning::Hosted WindowsTerminal interrupted login draft check. Verified original text before requesting focus.'
    $Field.SetFocus()
    $stable = 0
    for ($n=0;$n -lt 30;$n++) {
        Start-Sleep -Milliseconds 100
        if ($Field.Current.HasKeyboardFocus -and [DraftMouse]::BrowserFocused([IntPtr]$Window.Current.NativeWindowHandle)) {
            if (++$stable -ge 5) { return $true }
        } else { $stable = 0 }
    }
    return $false
}

function Write-ComposerState($Field, [string]$Stage, [string]$Text) {
    # Compare UIA representations without printing fields, clipboard or page text.
    $value = $null
    $empty = $matchesText = $readOnly = 'unknown'
    if ($Field.TryGetCurrentPattern([ValuePattern]::Pattern, [ref]$value)) {
        $state = $value.Current
        $empty = $state.Value.Length -eq 0
        $matchesText = $state.Value -ceq $Text
        $readOnly = $state.IsReadOnly
    }
    $hint = $Text.Length -gt 0 -and ($Text -ceq $Field.Current.Name -or $Text -ceq $Field.Current.HelpText)
    $focused = [AutomationElement]::FocusedElement
    $same = $null -ne $focused -and [Automation]::Compare($Field, $focused)
    Write-Host "::notice::Composer $Stage length=$($Text.Length) emptyValue=$empty valueMatchesText=$matchesText hintMatch=$hint readOnly=$readOnly focusedElement=$same"
    return ($empty -is [bool] -and $empty -and $hint -and !$readOnly -and $same)
}

function Test-Editor($title, $expected, [switch]$WriteDraft, [switch]$SelectSuffix) {
    $filter = [AndCondition]::new(
        [PropertyCondition]::new([AutomationElement]::ProcessIdProperty,$Owner.Id),
        [PropertyCondition]::new([AutomationElement]::NameProperty,$title))
    $edit = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Edit)
    $inputs = @()
    $dismissedCookies = $false
    $readyComposer = $null
    for ($i=0;$i -lt 80;$i++) {
        Start-Sleep -Milliseconds 500
        try {
            $window = [AutomationElement]::RootElement.FindFirst([TreeScope]::Children,$filter)
            if (!$window -or $window.Current.IsOffscreen) { continue }
            if (!$dismissedCookies -and $env:CHECK_LOGIN_CANCEL -eq 'true') {
                $buttons = $window.FindAll([TreeScope]::Descendants,
                    [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Button))
                $reject = @($buttons | Where-Object {
                    !$_.Current.IsOffscreen -and $_.Current.IsEnabled -and
                        $_.Current.Name -in 'Reject non-essential','Reject non-essential cookies','Reject all'
                })
                if ($reject.Count -eq 1) {
                    $reject[0].GetCurrentPattern([InvokePattern]::Pattern).Invoke()
                    $dismissedCookies = $true
                    Write-Host '::notice::Dismissed optional cookie prompt on disposable profile'
                    continue
                }
            }
            $inputs = @($window.FindAll([TreeScope]::Descendants,$edit) | Where-Object {
                !$_.Current.IsOffscreen -and !$_.Current.IsPassword -and $_.Current.IsEnabled
            })
            if ($inputs.Count -ne 1 -or $inputs[0].Current.Name -match 'email|phone|Apple ID|Apple Account') { continue }
            if ($WriteDraft -and $env:CHECK_LOGIN_CANCEL -eq 'true') {
                $login = $window.FindFirst([TreeScope]::Descendants,
                    [PropertyCondition]::new([AutomationElement]::NameProperty,'Log in'))
                if (!$login -or !$login.Current.IsEnabled -or $login.Current.IsOffscreen) {
                    $readyComposer = $null
                    continue
                }
                if (!$readyComposer -or ![Automation]::Compare($readyComposer,$inputs[0])) {
                    $readyComposer = $inputs[0]
                    continue
                }
            }
            # A focused composer already receives keyboard input. Avoid
            # repositioning its caret or clicking through a transient overlay.
            $alreadyFocused = $inputs[0].Current.HasKeyboardFocus -and
                [DraftMouse]::GetForegroundWindow() -eq [IntPtr]$window.Current.NativeWindowHandle
            if ($alreadyFocused) { break }
            if (!$WriteDraft -and $i -eq 4 -and (Restore-LoginDraftAfterTerminal $window $inputs[0] $expected)) {
                $alreadyFocused = $true
                break
            }
            # Only the login fixture may deliberately focus its own composer
            # before typing. Later checks only recover verified terminal interruptions.
            if ($WriteDraft -and $env:CHECK_LOGIN_CANCEL -eq 'true' -and $i -eq 4 -and
                [DraftMouse]::GetForegroundWindow() -ne [IntPtr]$window.Current.NativeWindowHandle) {
                $inputs[0].SetFocus()
                continue
            }
            # A WebView may expose only a nested text node at the default point.
            # Never click through a dialog or a different window.
            $rect = $inputs[0].Current.BoundingRectangle
            $found = $false
            foreach ($fraction in 0.25,0.5,0.75) {
                $point = [Windows.Point]::new([Math]::Floor($rect.Left+$rect.Width*$fraction),
                    [Math]::Floor($rect.Top+$rect.Height/2))
                $hit = [AutomationElement]::FromPoint($point)
                for ($depth=0; $hit -and $depth -lt 5; $depth++) {
                    if ([Automation]::Compare($hit,$inputs[0])) { $found=$true; break }
                    $hit = [TreeWalker]::RawViewWalker.GetParent($hit)
                }
                if ($found) { break }
            }
            if ($found) {
                Write-Host "::notice::Verified alternate editor point in $title by UI Automation hit testing"
                break
            }
        } catch [ElementNotAvailableException] { continue }
    }
    if ($i -eq 80) {
        # A foreign foreground window precludes sending Ctrl+A/C. Inspect only
        # the known synthetic draft through the app-owned automation element.
        if (!$WriteDraft -and $env:CHECK_LOGIN_CANCEL -eq 'true' -and $inputs.Count -eq 1) {
            try {
                $field = $inputs[0]
                if ($window.Current.ProcessId -eq $Owner.Id -and !$field.Current.IsPassword -and
                    $field.Current.Name -notmatch 'email|phone|Apple ID|Apple Account') {
                    $document = $field.GetCurrentPattern([TextPattern]::Pattern).DocumentRange
                    $preserved = $document.GetText(-1).TrimEnd([char[]]"`r`n") -ceq $expected
                    Write-Host "::error::Login cancellation focus timeout in $title draftPreserved=$preserved"
                }
            } catch {
                Write-Host "::error::Draft state unavailable after login cancellation in $title"
            }
        }
        [uint32]$other = 0
        [void][DraftMouse]::GetWindowThreadProcessId([DraftMouse]::GetForegroundWindow(),[ref]$other)
        $name = (Get-Process -Id $other -ErrorAction Ignore).ProcessName
        Write-Host "::error::Draft timeout foreground process $name, target owns foreground=$($other -eq $Owner.Id)"
        if ($window) {
            $docs = $window.FindAll([TreeScope]::Descendants,[PropertyCondition]::new(
                [AutomationElement]::ControlTypeProperty,[ControlType]::Document))
            $chat = @($docs | Where-Object { $_.Current.Name -match 'ChatGPT' }).Count
            $interstitial = @($docs | Where-Object { $_.Current.Name -match 'Just a moment|Access denied|Attention Required' }).Count
            $offline = $window.FindFirst([TreeScope]::Descendants,[PropertyCondition]::new(
                [AutomationElement]::NameProperty,'Unable to connect'))
            Write-Host "::error::Access interstitials=$interstitial offline=$($null -ne $offline)"
            Write-Host "::error::Window visible=$(!$window.Current.IsOffscreen) documents=$($docs.Count) chatDocuments=$chat"
            if ($inputs.Count -eq 1) {
                $account = $inputs[0].Current.Name -match 'email|phone|Apple ID|Apple Account'
                Write-Host "::error::Account field=$account focused=$($inputs[0].Current.HasKeyboardFocus) bounds=$($inputs[0].Current.BoundingRectangle)"
            }
        }
        Write-Host "::error::No unique draft editor in $title write=$WriteDraft visibleInputs=$($inputs.Count)"
        throw "No unique editor in $title"
    }
    if (!$alreadyFocused) {
        if (![DraftMouse]::SetCursorPos($point.X,$point.Y)) { throw 'Cursor unavailable' }
        Start-Sleep -Milliseconds 200
        [DraftMouse]::mouse_event(2,0,0,0,0)
        [DraftMouse]::mouse_event(4,0,0,0,0)
        Start-Sleep -Milliseconds 500
    }
    if (!$inputs[0].Current.HasKeyboardFocus) { throw "No editor focus in $title" }
    $handle = [IntPtr]$window.Current.NativeWindowHandle
    if ($WriteDraft) {
        if ($env:CHECK_LOGIN_CANCEL -eq 'true') {
            # During page startup the UIA field can report logical focus
            # while keyboard focus still belongs to the outer frame.
            $ready = 0
            for ($sample=0; $sample -lt 60; $sample++) {
                if ($inputs[0].Current.HasKeyboardFocus -and [DraftMouse]::BrowserFocused($handle)) {
                    if (++$ready -eq 5) { break }
                } else { $ready = 0 }
                Start-Sleep -Milliseconds 100
            }
            if ($ready -lt 5) { throw "Login composer did not stabilize in $title" }
        }
        $beforePaste = $null
        $emptyHint = $false
        if ($env:CHECK_LOGIN_CANCEL -eq 'true' -or $env:CHECK_RELOAD_DRAFT -eq 'true') {
            $beforePaste = $inputs[0].GetCurrentPattern([TextPattern]::Pattern).DocumentRange.GetText(-1).TrimEnd([char[]]"`r`n")
            $emptyHint = Write-ComposerState $inputs[0] 'before' $beforePaste
        }
        for ($attempt=1; $attempt -le 5; $attempt++) {
            try { Set-Clipboard -Value $expected -ErrorAction Stop; break }
            catch {
                if ($attempt -eq 5) { throw }
                Start-Sleep -Milliseconds 200
            }
        }
        if (!$inputs[0].Current.HasKeyboardFocus) { throw "Lost editor focus before select all in $title" }
        # Ctrl+A in an empty contenteditable can select the surrounding page.
        # Keep the replacement path when the companion inherits an existing draft.
        if (!$emptyHint) {
            [DraftMouse]::DraftShortcut($Owner.Id,$handle,0x41)
            Start-Sleep -Milliseconds 400
        }
        for ($attempt=0; $attempt -lt 2; $attempt++) {
            if ((Get-Clipboard -Raw) -cne $expected) { throw 'Draft clipboard changed before paste' }
            # Get-Clipboard and clipboard listeners can briefly contend with WebView2.
            $idle = 0
            $seq = [DraftMouse]::GetClipboardSequenceNumber()
            for ($sample=0; $sample -lt 40; $sample++) {
                Start-Sleep -Milliseconds 50
                if ([DraftMouse]::GetClipboardSequenceNumber() -ne $seq) { throw 'Clipboard changed during paste preparation' }
                if (![DraftMouse]::ClipboardBusy() -and [DraftMouse]::KeysReleased(0x41) -and [DraftMouse]::KeysReleased(0x56)) {
                    if (++$idle -eq 3) { break }
                } else { $idle = 0 }
            }
            if ($idle -lt 3) { throw 'Clipboard or modifier keys busy before paste' }
            if ($inputs[0].Current.HasKeyboardFocus -and
                [DraftMouse]::TryDraftShortcut($Owner.Id,$handle,0x56)) {
                if ('LaunchFocus' -as [type]) { [LaunchFocus]::Mark("paste sent $title") }
                break
            }
            if ($attempt -or $null -eq $beforePaste -or
                !(Restore-LoginDraftAfterTerminal $window $inputs[0] $beforePaste)) {
                throw "Lost browser or editor focus before paste in $title"
            }
            # The original paste was never dispatched. Recheck the unmodified field.
            $current = $inputs[0].GetCurrentPattern([TextPattern]::Pattern).DocumentRange.GetText(-1).TrimEnd([char[]]"`r`n")
            if ($current -cne $beforePaste) { throw 'Editor changed during paste preparation' }
            if (!$emptyHint) {
                [DraftMouse]::DraftShortcut($Owner.Id,$handle,0x41)
                Start-Sleep -Milliseconds 400
            }
        }
        if ($env:CHECK_LOGIN_CANCEL -ne 'true' -and $env:CHECK_RELOAD_DRAFT -ne 'true') { Start-Sleep -Seconds 2 }
    }
    if ($env:CHECK_LOGIN_CANCEL -eq 'true' -or $env:CHECK_RELOAD_DRAFT -eq 'true') {
        # Paste is asynchronous. Read the actual document, never retype a lost draft.
        $deadline = [Diagnostics.Stopwatch]::StartNew()
        do {
            $pattern = $inputs[0].GetCurrentPattern([TextPattern]::Pattern)
            $editorText = $pattern.DocumentRange.GetText(-1).TrimEnd([char[]]"`r`n")
            if (!$WriteDraft -or $editorText -ceq $expected) { break }
            Start-Sleep -Milliseconds 100
        } while ($deadline.ElapsedMilliseconds -lt 5000)
        if ($editorText -cne $expected) {
            if ($WriteDraft) {
                $same = $beforePaste -ceq $editorText
                [void](Write-ComposerState $inputs[0] 'mismatch' $editorText)
                $clipboardIntact = (Get-Clipboard -Raw) -ceq $expected
                Write-Host "::error::Paste unchanged=$same clipboardIntact=$clipboardIntact prefix=$($expected.StartsWith($editorText,[StringComparison]::Ordinal))"
            }
            Write-Host "::error::Editor mismatch in $title write=$WriteDraft length=$($editorText.Length) expectedLength=$($expected.Length) browser=$([DraftMouse]::BrowserFocused($handle)) field=$($inputs[0].Current.HasKeyboardFocus)"
            throw 'Unexpected login draft in editor'
        }
    }
    if (![DraftMouse]::BrowserFocused($handle) -and
        !(Restore-LoginDraftAfterTerminal $window $inputs[0] $expected)) {
        throw "Browser lost focus before selecting the draft in $title"
    }
    Set-Clipboard -Value 'reset'
    if (!$inputs[0].Current.HasKeyboardFocus) { throw "Lost editor focus before copy in $title" }
    [DraftMouse]::DraftShortcut($Owner.Id,$handle,0x41)
    if ($env:CHECK_LOGIN_CANCEL -eq 'true' -or $env:CHECK_RELOAD_DRAFT -eq 'true') {
        for ($n=0;$n -lt 20;$n++) {
            Start-Sleep -Milliseconds 150
            $selection = $pattern.GetSelection()
            if ($selection.Count -eq 1 -and $selection[0].GetText(-1).TrimEnd([char[]]"`r`n") -ceq $expected) { break }
        }
        if ($n -eq 20) { throw "Draft selection not confirmed in $title" }
    } else { Start-Sleep -Milliseconds 400 }
    if (![DraftMouse]::BrowserFocused($handle) -and (Restore-LoginDraftAfterTerminal $window $inputs[0] $expected)) {
        $selection = $pattern.GetSelection()
        if ($selection.Count -ne 1 -or $selection[0].GetText(-1).TrimEnd([char[]]"`r`n") -cne $expected) {
            throw 'Draft selection changed during foreground interruption'
        }
    }
    if (!$inputs[0].Current.HasKeyboardFocus) { throw "Lost selection focus in $title" }
    if ($env:CHECK_LOGIN_CANCEL -eq 'true') {
        Start-Sleep -Milliseconds 150
        $selection = $pattern.GetSelection()
        if ($selection.Count -ne 1 -or $selection[0].GetText(-1).TrimEnd([char[]]"`r`n") -cne $expected -or
            !$inputs[0].Current.HasKeyboardFocus -or ![DraftMouse]::BrowserFocused($handle)) {
            throw 'Login draft selection or keyboard focus changed before copy'
        }
    }
    # Wait for Ctrl+A release and a quiet clipboard. Never replay Ctrl+C.
    $sequence = [DraftMouse]::GetClipboardSequenceNumber()
    $quiet = 0
    for ($poll=0; $poll -lt 40; $poll++) {
        Start-Sleep -Milliseconds 50
        $current = [DraftMouse]::GetClipboardSequenceNumber()
        if ($sequence -eq $current -and ![DraftMouse]::ClipboardBusy() -and
            [DraftMouse]::KeysReleased(0x41) -and [DraftMouse]::KeysReleased(0x43)) {
            $quiet++
            if ($quiet -ge 3) { break }
        } else { $quiet = 0 }
        $sequence = $current
    }
    if ($quiet -lt 3) { throw "Clipboard or modifier keys still busy before copy in $title" }
    if (!$inputs[0].Current.HasKeyboardFocus) { throw "Editor lost focus before Ctrl+C in $title" }
    if ($env:CHECK_LOGIN_CANCEL -eq 'true' -or $env:CHECK_RELOAD_DRAFT -eq 'true') {
        $selection = $pattern.GetSelection()
        if ($selection.Count -ne 1 -or $selection[0].GetText(-1).TrimEnd([char[]]"`r`n") -cne $expected) {
            throw "Selection changed while waiting for clipboard in $title"
        }
    }
    if (![DraftMouse]::TryDraftShortcut($Owner.Id,$handle,0x43)) {
        # False means SendInput was never called. Never reconstruct a lost selection.
        if (!(Restore-LoginDraftAfterTerminal $window $inputs[0] $expected)) {
            throw "No copy sent after foreground loss in $title"
        }
        $probe = $inputs[0].GetCurrentPattern([TextPattern]::Pattern)
        $ranges = $probe.GetSelection()
        if ($probe.DocumentRange.GetText(-1).TrimEnd([char[]]"`r`n") -cne $expected -or
            $ranges.Count -ne 1 -or $ranges[0].GetText(-1).TrimEnd([char[]]"`r`n") -cne $expected -or
            !$inputs[0].Current.HasKeyboardFocus -or [DraftMouse]::ClipboardBusy() -or
            [DraftMouse]::GetClipboardSequenceNumber() -ne $sequence -or ![DraftMouse]::KeysReleased(0x43)) {
            throw "Copy preconditions changed during terminal interruption in $title"
        }
        [DraftMouse]::DraftShortcut($Owner.Id,$handle,0x43)
    }
    if ('LaunchFocus' -as [type]) { [LaunchFocus]::Mark("copy sent $title") }
    for ($n=0;$n -lt 30;$n++) {
        Start-Sleep -Milliseconds 200
        $actual = Get-Clipboard -Raw
        if ($actual -cne 'reset') { break }
    }
    if ($actual -cne $expected) {
        $changed = [DraftMouse]::GetClipboardSequenceNumber() -ne $sequence
        $intact = $selected = 'unknown'
        try {
            $probe = $inputs[0].GetCurrentPattern([TextPattern]::Pattern)
            $intact = $probe.DocumentRange.GetText(-1).TrimEnd([char[]]"`r`n") -ceq $expected
            $ranges = $probe.GetSelection()
            $selected = $ranges.Count -eq 1 -and $ranges[0].GetText(-1).TrimEnd([char[]]"`r`n") -ceq $expected
        } catch [ElementNotAvailableException] { $intact = 'detached' }
        Write-Host "::error::Copy state clipboardChanged=$changed textIntact=$intact selectionIntact=$selected browserFocused=$([DraftMouse]::BrowserFocused($handle))"
        Write-Host "::error::Draft copy mismatch in $title write=$WriteDraft length=$($actual.Length) reset=$($actual -ceq 'reset')"
        throw 'Unexpected clipboard result'
    }
    Write-Host "PASS draft $title write=$WriteDraft"
    if ($SelectSuffix) {
        if (!$inputs[0].Current.HasKeyboardFocus) { throw 'Focus lost before selection' }
        $text = $inputs[0].GetCurrentPattern([TextPattern]::Pattern)
        $suffix = $expected.Substring($expected.Length-3)
        $range = $text.DocumentRange.FindText($suffix,$true,$false)
        if (!$range) { throw 'Draft suffix missing before selection' }
        $range.Select()
        Test-DraftSelection $inputs[0] $suffix 'initial selection'
        return $inputs[0]
    }
}
function Test-DraftSelection($editor, $expected, $stage='selection') {
    $text = $editor.GetCurrentPattern([TextPattern]::Pattern)
    for ($i=0;$i -lt 15;$i++) {
        $ranges = $text.GetSelection()
        if ($ranges.Count -eq 1 -and $ranges[0].GetText(-1) -ceq $expected) { return }
        Start-Sleep -Milliseconds 100
    }
    Write-Host "::error::Companion selection mismatch during $stage"
    throw 'Unexpected companion draft selection'
}
