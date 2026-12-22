using namespace System.Windows.Automation
param([Parameter(Mandatory)][System.Diagnostics.Process]$Owner)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') { throw 'Hosted desktop required' }
if ($env:PIN_SHELL -eq 'true') {
    $developer = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings'
    if (!(Test-Path $developer)) { New-Item $developer -Force | Out-Null }
    New-ItemProperty $developer -Name TaskbarEndTask -Value 1 -PropertyType DWord -Force | Out-Null
}
Add-Type @'
using System.Runtime.InteropServices;
public static class JumpInput {
    [DllImport("user32.dll")] public static extern void keybd_event(byte key,byte scan,uint flags,System.UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags,uint x,uint y,uint data,System.UIntPtr extra);
}
'@
function Invoke-JumpClick($Element,[switch]$Right) {
    $rect = $Element.Current.BoundingRectangle
    Write-Host "Shell bounds $rect"
    if ($rect.IsEmpty -or $rect.Width -lt 2 -or $rect.Height -lt 2) { throw 'Missing shell bounds' }
    if (![JumpInput]::SetCursorPos(($rect.X+$rect.Width/2),($rect.Y+$rect.Height/2))) { throw 'Pointer unavailable' }
    Start-Sleep -Milliseconds 150
    $down = if ($Right) { 8 } else { 2 }
    [JumpInput]::mouse_event($down,0,0,0,[UIntPtr]::Zero)
    Start-Sleep -Milliseconds 160
    [JumpInput]::mouse_event(2*$down,0,0,0,[UIntPtr]::Zero)
    if ($Right) { return $rect }
}
$tasks = 'Open companion window','Reload','Quit ClassicChat'
function Invoke-JumpTask([int]$Index) {
    $bar = [AutomationElement]::FromHandle([ClassicTrayTest]::Taskbar())
    $children = $bar.FindAll([TreeScope]::Descendants,[Condition]::TrueCondition)
    $buttons = @($children | Where-Object {
        $_.Current.Name -match '^ClassicChat' -and $_.Current.ClassName -notmatch 'Tray|Notify' -and
            ($_.Current.ClassName -match 'TaskListButton' -or
             [TreeWalker]::ControlViewWalker.GetParent($_).Current.ClassName -eq 'MSTaskListWClass')
    })
    if ($buttons.Count -ne 1) {
        foreach ($child in $children) {
            Write-Host "Bar item $($child.Current.ClassName) $($child.Current.ControlType.ProgrammaticName) $($child.Current.Name)"
        }
    }
    foreach ($button in $buttons) { Write-Host "Candidate $($button.Current.Name) $($button.Current.ClassName)" }
    if ($buttons.Count -ne 1) { throw 'Expected a unique ClassicChat taskbar button' }
    # Shell anchors the popup at the click. New taskbar entries can shift
    # the button while the popup is already visible.
    $rect = Invoke-JumpClick $buttons[0] -Right
    Start-Sleep -Seconds 3
    if ($buttons[0].Current.ClassName -match 'TaskListButton') {
        # Capture only the shell region on the fresh hosted runner.
        Add-Type -AssemblyName System.Drawing,System.Windows.Forms
        $screen = [Windows.Forms.Screen]::PrimaryScreen.Bounds
        $x = [Math]::Clamp([int]($rect.X+$rect.Width/2-240),0,($screen.Width-480))
        $image = [Drawing.Bitmap]::new(480,420)
        $graphics = [Drawing.Graphics]::FromImage($image)
        try {
            $graphics.CopyFromScreen($x,($screen.Height-420),0,0,$image.Size)
            $image.Save((Join-Path $env:RUNNER_TEMP "jump-$Index.png"),[Drawing.Imaging.ImageFormat]::Png)
            $dark = $image.GetPixel(332,206).G -lt 128
            if ($dark -ne ($mode -eq 0)) { throw 'Shell menu theme differs from Windows mode' }
            # XAML jump lists may not expose UIA nodes. Match all three text
            # masks from the 100% hosted desktop before clicking any row.
            $expected = @('FUPIf8t7MG+Z6fs7f2mKhO2xE46iWTIwstmaOFtyJlE=','EL2DKZW4T3aPpI5r/i8tGZ4g99F8Lwfsnbjo2ayWHzs=','Esni1ssDvBpFQ05Jeq7vqJiW5TTrC3gF/nnMLkIPwqY=')
            $match = $true
            $shift = if ($env:PIN_SHELL -eq 'true') { 32 } else { 0 }
            if ($dark) { $profiles = Get-Content "$PSScriptRoot/jumplist-dark-columns.txt" }
            for ($row=0;$row -lt 3;$row++) {
                $y = 176+32*$row-$shift
                if ($dark) {
                    # Compare the vertical ink count in each column. The selected
                    # background changes antialiasing along a few glyph edges.
                    # Fourth profile is the first row highlighted after opening mini.
                    $profile = if ($row -eq 0 -and $image.GetPixel(332,$y).G -gt 50) { 3 } else { $row }
                    $reference = [Convert]::FromBase64String($profiles[$profile])
                    $difference = 0
                    $ink = 0
                    foreach ($u in 135..310) {
                        $count = 0
                        foreach ($v in ($y-9)..($y+9)) {
                            if ($image.GetPixel($u,$v).G -gt 135) { $count++ }
                        }
                        $difference += [Math]::Abs($count - $reference[$u-135])
                        $ink += $reference[$u-135]
                    }
                    Write-Host "Dark row $row deviation $difference/$ink"
                    if (!$ink -or $difference -gt 0.10*$ink) { $match = $false }
                    continue
                }
                $mask = [Text.StringBuilder]::new()
                foreach ($v in ($y-9)..($y+9)) {
                    foreach ($u in 135..310) {
                        [void]$mask.Append([int]($image.GetPixel($u,$v).G -lt 155))
                    }
                }
                $hash = [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes($mask.ToString())))
                # Shell remembers the previously selected row on reopening.
                if ($row -eq 0 -and $hash -ceq 'JxxeCj0qBz98xKU866HTWlRpUdIXrPjkcX1u9Injb+0=') { continue }
                if ($row -eq 1 -and $hash -ceq 'uFMOoKvVu+KMbe6AcZJlE+B+LZdCk47Huu/PUWe9cBM=') { continue }
                if ($hash -cne $expected[$row]) { Write-Host "Mask $row $hash"; $match = $false }
            }
            if ($match) {
                if ($env:PIN_SHELL -eq 'true') {
                    # On these English 100% desktops the Unpin label extends beyond Pin.
                    $ink = 0
                    foreach ($u in 233..261) {
                        foreach ($v in (301-$shift)..(317-$shift)) {
                            $green = $image.GetPixel($u,$v).G
                            if (($dark -and $green -gt 135) -or (!$dark -and $green -lt 155)) { $ink++ }
                        }
                    }
                    Write-Host "Pin row trailing ink $ink"
                    if ($Index -eq 3) {
                        if ($ink) { throw 'Unexpected initial pin state' }
                        Invoke-JumpClick @{Current=@{BoundingRectangle=[Drawing.Rectangle]::new(($x+140),($screen.Height-420+299-$shift),76,20)}}
                        Start-Sleep 3
                        return
                    }
                    if ($ink -lt 12) { throw 'Expected Unpin from taskbar' }
                    Write-Host 'PASS pinned taskbar row'
                }
                $target = @{Current=@{BoundingRectangle=[Drawing.Rectangle]::new(($x+140),($screen.Height-420+166+32*$Index-$shift),120,20)}}
                Invoke-JumpClick $target
                Write-Host "PASS visual jump list order and click $($tasks[$Index])"
                Start-Sleep -Seconds 1
                return
            }
        } finally {
            $graphics.Dispose()
            $image.Dispose()
        }
    }
    if ($env:PIN_SHELL -eq 'true') { throw 'Unable to verify pinned menu geometry' }
    $condition = [PropertyCondition]::new([AutomationElement]::NameProperty,$tasks[0])
    $first = [AutomationElement]::RootElement.FindFirst([TreeScope]::Descendants,$condition)
    if (!$first) {
        Write-Host 'Opening context menu from focused taskbar button'
        $buttons[0].SetFocus()
        Start-Sleep -Milliseconds 400
        if (!$buttons[0].Current.HasKeyboardFocus) { throw 'Taskbar button focus failed' }
        [JumpInput]::keybd_event(0x5d,0,1,[UIntPtr]::Zero)
        [JumpInput]::keybd_event(0x5d,0,3,[UIntPtr]::Zero)
        Start-Sleep -Seconds 2
        $first = [AutomationElement]::RootElement.FindFirst([TreeScope]::Descendants,$condition)
    }
    if (!$first) {
        foreach ($window in [AutomationElement]::RootElement.FindAll([TreeScope]::Children,[Condition]::TrueCondition)) {
            Write-Host "Shell root $($window.Current.ClassName) $($window.Current.Name)"
            if ($window.Current.ClassName -match 'CoreWindow|Xaml|Jump|Popup|#32768') {
                foreach ($node in $window.FindAll([TreeScope]::Descendants,[Condition]::TrueCondition) | Select-Object -First 30) {
                    Write-Host "Shell node $($node.Current.ClassName) $($node.Current.Name)"
                }
            }
        }
        throw 'No companion task in shell menu'
    }
    $parent = $first
    for ($i=0;$i -lt 6;$i++) {
        $parent = [TreeWalker]::ControlViewWalker.GetParent($parent)
        if (!$parent -or $parent.Current.ProcessId -ne $first.Current.ProcessId) { break }
        $items = @($parent.FindAll([TreeScope]::Descendants,[Condition]::TrueCondition) |
            Where-Object { $_.Current.Name -cin $tasks })
        if ($items.Count -eq 3) {
            if (($items.Current.Name -join '|') -cne ($tasks -join '|')) { throw 'Wrong task order' }
            Invoke-JumpClick $items[$Index]
            Write-Host "PASS jump list order and click $($tasks[$Index])"
            Start-Sleep -Milliseconds 800
            return
        }
    }
    throw 'Jump list is incomplete'
}
Start-Sleep 4
if ($env:SWITCH_SHELL -eq 'true') {
    $themeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    $original = Get-ItemProperty -Path $themeKey
    $next = if ($original.SystemUsesLightTheme -eq 0) { 1 } else { 0 }
    & "$PSScriptRoot/set-shell-theme.ps1" -Mode $next -SystemOnly
    $changed = Get-ItemProperty -Path $themeKey
    if ($changed.SystemUsesLightTheme -ne $next -or $changed.AppsUseLightTheme -ne $original.AppsUseLightTheme) {
        throw 'Expected only Windows mode to change'
    }
    Write-Host "Changed Windows mode to $next without changing app theme"
}
$folder = Join-Path $env:APPDATA 'Microsoft/Windows/Recent/CustomDestinations'
$matchesFound = 0
foreach ($entry in Get-ChildItem -LiteralPath $folder -Force -File -Filter '*.customDestinations-ms') {
    $bytes = [IO.File]::ReadAllBytes($entry.FullName)
    # Each serialized link can begin at an odd byte offset.
    $views = @([Text.Encoding]::Unicode.GetString($bytes),[Text.Encoding]::Unicode.GetString($bytes,1,$bytes.Length-1))
    function Find-JumpText([string]$Text) {
        for ($offset=0; $offset -lt 2; $offset++) {
            $pos = $views[$offset].IndexOf($Text,[StringComparison]::OrdinalIgnoreCase)
            if ($pos -ge 0) { return 2*$pos+$offset }
        }
        return -1
    }
    if ((Find-JumpText $Owner.Path) -lt 0 -and (Find-JumpText 'Quit ClassicChat') -lt 0) { continue }
    $matchesFound++
    foreach ($group in @($tasks, @('--open-companion','--reload','--quit'), @('companion.ico','reload.ico','quit.ico'))) {
        $last = -1
        foreach ($value in $group) {
            $pos = Find-JumpText $value
            if ($pos -le $last) { throw "Missing or unordered shell entry $value at $pos" }
            $last = $pos
        }
    }
    Write-Host 'PASS jump list labels, arguments and icons persisted in order'
    # Shell Link headers are preceded by CLSIDs in a CustomDestinations stream.
    # Decode a copy with the Windows shell. Never execute the extracted links.
    $signature = '\x4c\x00\x00\x00\x01\x14\x02\x00\x00\x00\x00\x00\xc0\x00\x00\x00\x00\x00\x00\x46'
    $headers = [regex]::Matches([Text.Encoding]::Latin1.GetString($bytes), $signature)
    if ($headers.Count -ne 3) { throw "Expected three Shell Links, got $($headers.Count)" }
    $scratch = New-Item -ItemType Directory -Path (Join-Path $env:RUNNER_TEMP ([guid]::NewGuid().ToString()))
    $shell = (New-Object -ComObject Shell.Application).Namespace($scratch.FullName)
    $reader = New-Object -ComObject WScript.Shell
    for ($i=0; $i -lt 3; $i++) {
        $start = $headers[$i].Index
        $end = if ($i -lt 2) { $headers[$i+1].Index - 16 } else { $bytes.Length - 4 }
        $path = Join-Path $scratch.FullName "$i.lnk"
        [IO.File]::WriteAllBytes($path,$bytes[$start..($end-1)])
        $link = $reader.CreateShortcut($path)
        $title = $shell.ParseName("$i.lnk").ExtendedProperty('System.Title')
        $expectedArg = @('--open-companion','--reload','--quit')[$i]
        $mode = Get-ItemPropertyValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name SystemUsesLightTheme -ErrorAction SilentlyContinue
        $prefix = if ($mode -eq 0) { '' } else { 'light-' }
        $icon = Join-Path (Split-Path $Owner.Path) ($prefix + @('companion.ico','reload.ico','quit.ico')[$i])
        if ($title -cne $tasks[$i] -or $link.TargetPath -ne $Owner.Path -or
            $link.Arguments -cne $expectedArg -or $link.IconLocation.Replace(', ', ',') -ne "$icon,0") {
            throw "Link $i mismatch $title $($link.TargetPath) $($link.Arguments) $($link.IconLocation)"
        }
        Write-Host "PASS decoded link $title $expectedArg $icon"
    }
}
if ($matchesFound -ne 1) { throw "Expected one persisted jump list, found $matchesFound" }
$root = [AutomationElement]::FromHandle($main)
$documentType = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Document)
function Get-ChatDocumentId {
    try {
        $doc = $root.FindFirst([TreeScope]::Descendants,$documentType)
        if ($doc -and $doc.Current.Name -match 'ChatGPT' -and
            $doc.FindFirst([TreeScope]::Descendants,[PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Button))) {
            return ($doc.GetRuntimeId() -join '.')
        }
    } catch [ElementNotAvailableException] { return $null }
}
Wait-ClassicCondition 'accessible ChatGPT document before Reload' { !!(Get-ChatDocumentId) }
$before = Get-ChatDocumentId
Start-Sleep 1
if (!$before -or (Get-ChatDocumentId) -ne $before) { throw 'Unstable document before Reload' }
if ($env:PIN_SHELL -eq 'true') { Invoke-JumpTask 3 }
Invoke-JumpTask 1
$Owner.Refresh()
if ($Owner.HasExited -or !$Owner.Responding) { throw 'Main process lost after Reload' }
Wait-ClassicCondition 'Reload replaces ChatGPT document in same main window' {
    $after = Get-ChatDocumentId
    $after -and $after -ne $before -and $Owner.MainWindowHandle -eq $main
}
Invoke-JumpTask 0
Wait-ClassicCondition 'jump list opens companion' { (Find-ClassicWindow 'mini') -ne [IntPtr]::Zero }
Invoke-JumpTask 2
if (!$Owner.WaitForExit(15000) -or $Owner.ExitCode -ne 0) { throw 'Jump list quit failed' }
Write-Host 'PASS jump list quit'
