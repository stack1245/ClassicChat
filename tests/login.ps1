using namespace System.Windows.Automation
param([Parameter(Mandatory)][System.Diagnostics.Process]$Owner)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') {
    throw 'Requires a fresh hosted Windows desktop'
}
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
if ($env:LOGIN_PROVIDER -eq 'Draft') {
    & "$PSScriptRoot/draft.ps1" -Owner $Owner
    return
}
function Test-ProviderEntry($button, [string]$provider) {
    $windowFilter = [PropertyCondition]::new([AutomationElement]::ProcessIdProperty,$Owner.Id)
    $documents = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Document)
    $edits = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Edit)
    $button.GetCurrentPattern([InvokePattern]::Pattern).Invoke()
    Write-Host "Invoked provider $provider"
    $seen = $false
    for ($step=0;$step -lt 75;$step++) {
        Start-Sleep -Milliseconds 600
        try {
            foreach ($hostWindow in [AutomationElement]::RootElement.FindAll([TreeScope]::Children,$windowFilter)) {
                if ($hostWindow.Current.IsOffscreen) { continue }
                foreach ($doc in $hostWindow.FindAll([TreeScope]::Descendants,$documents)) {
                    if ($doc.Current.IsOffscreen -or $doc.Current.Name -notmatch $provider) { continue }
                    $seen = $true
                    foreach ($box in $doc.FindAll([TreeScope]::Descendants,$edits)) {
                        if (!$box.Current.IsOffscreen -and $box.Current.IsEnabled -and
                            $box.Current.Name -match 'email|phone|Apple ID|Apple Account') {
                            Write-Host "PASS $provider sign-in document and visible account input in ClassicChat"
                            return
                        }
                    }
                }
            }
        } catch [ElementNotAvailableException] { continue }
    }
    Write-Host "::error::Provider $provider document seen=$seen, account input unconfirmed"
    throw "Provider $provider document seen=$seen, account input unconfirmed"
}
function Test-LoginEntry($window, $label, [switch]$Cancel) {
    $root = [AutomationElement]::FromHandle($window)
    $controls = [OrCondition]::new(
        [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Button),
        [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Hyperlink),
        [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Edit))
    $clicked = $false
    $dismissed = $false
    $readyProvider = $null
    $terminalRecovery = $false
    $readyEmail = $null
    for ($i=0;$i -lt 45;$i++) {
        Start-Sleep -Milliseconds 650
        try {
            $visible = @($root.FindAll([TreeScope]::Descendants,$controls) | Where-Object {
                !$_.Current.IsOffscreen -and $_.Current.IsEnabled
            })
            $names = @($visible | ForEach-Object { $_.Current.Name })
            $providers = @($names | Where-Object { $_ -match '^Continue with (Google|Microsoft|Apple)$' })
            $email = @($visible | Where-Object {
                $_.Current.ControlType -eq [ControlType]::Edit -and $_.Current.Name -match 'email'
            })
            if ($dismissed) {
                if (!$email.Count -and !$providers.Count -and 'Log in' -in $names -and
                    $root.Current.NativeWindowHandle -eq $window.ToInt32() -and
                    $root.Current.ProcessId -eq $Owner.Id) {
                    Write-Host "PASS $label returned to original window after Escape"
                    return
                }
                continue
            }
            if ($clicked -and $email.Count -and 'Continue with Google' -in $providers -and 'Continue with Apple' -in $providers) {
                $bounds = $root.Current.BoundingRectangle
                foreach ($control in $visible) {
                    if ($control.Current.Name -in $providers -or $control -in $email) {
                        $box = $control.Current.BoundingRectangle
                        if ($box.IsEmpty -or !$bounds.Contains($box)) { throw "Clipped login control in $label" }
                    }
                }
                Write-Host "PASS $label email entry and provider controls $($providers -join ', ')"
                if ($Cancel) {
                    # During dialog animation WebView2 can replace the email
                    # element. Require the same focused field on two polls.
                    if ($email.Count -ne 1) { $readyEmail = $null; continue }
                    if (![DraftMouse]::BrowserFocused([IntPtr]$window)) {
                        $readyEmail = $null
                        $front = [DraftMouse]::GetForegroundWindow()
                        [uint32]$frontId = 0
                        [void][DraftMouse]::GetWindowThreadProcessId($front,[ref]$frontId)
                        if (!$terminalRecovery -and $env:RUNNER_ARCH -eq 'ARM64' -and
                            (Get-Process -Id $frontId -ErrorAction Ignore).ProcessName -eq 'WindowsTerminal' -and
                            $front -eq [DraftMouse]::GetForegroundWindow() -and
                            $root.Current.ProcessId -eq $Owner.Id) {
                            $terminalRecovery = $true
                            Write-Host "::warning::WindowsTerminal interrupted $label before Escape. Refocusing the empty login field."
                            $email[0].SetFocus()
                        } elseif ($front -eq [IntPtr]$window) {
                            $email[0].SetFocus()
                        }
                        continue
                    }
                    if (!$email[0].Current.HasKeyboardFocus) {
                        $readyEmail = $null
                        $email[0].SetFocus()
                        continue
                    }
                    if (!$readyEmail -or ![Automation]::Compare($readyEmail,$email[0])) {
                        $readyEmail = $email[0]
                        continue
                    }
                    if (![DraftMouse]::KeysReleased(0x1b)) {
                        $readyEmail = $null
                        continue
                    }
                    if ('LaunchFocus' -as [type]) { [LaunchFocus]::Mark("Escape $label") }
                    [DraftMouse]::CancelLogin($Owner.Id,[IntPtr]$window)
                    $dismissed = $true
                    continue
                }
                if ($env:LOGIN_WINDOW -eq $label) {
                    if ($env:LOGIN_PROVIDER -notin 'Google','Apple') { throw 'Unknown provider' }
                    $choice = @($visible | Where-Object { $_.Current.Name -eq "Continue with $env:LOGIN_PROVIDER" })
                    if ($choice.Count -ne 1) { throw 'Expected one provider button' }
                    # Do not invoke a transient button during the login animation.
                    if (!$readyProvider -or ![Automation]::Compare($readyProvider,$choice[0])) {
                        $readyProvider = $choice[0]
                        continue
                    }
                    if ('LaunchFocus' -as [type]) { [LaunchFocus]::Mark("provider $label") }
                    Test-ProviderEntry $choice[0] $env:LOGIN_PROVIDER
                }
                return
            }
            $readyEmail = $null
            if (!$clicked) {
                $login = $visible | Where-Object { $_.Current.Name -eq 'Log in' } | Select-Object -First 1
                if ($login) {
                    $login.GetCurrentPattern([InvokePattern]::Pattern).Invoke()
                    $clicked = $true
                    Write-Host "PASS $label invoked Log in"
                }
            }
        } catch [ElementNotAvailableException] { $readyEmail = $null; continue }
    }
    if ($Cancel) {
        [uint32]$foregroundId = 0
        [void][DraftMouse]::GetWindowThreadProcessId([DraftMouse]::GetForegroundWindow(),[ref]$foregroundId)
        $foreground = (Get-Process -Id $foregroundId -ErrorAction Ignore).ProcessName
        Write-Host "::error::Cancel state foreground=$foreground browser=$([DraftMouse]::BrowserFocused([IntPtr]$window)) stableEmail=$($null -ne $readyEmail)"
    }
    Write-Host "::error::Entry diagnostics $label clicked=$clicked escape=$dismissed visible=$($visible.Count) providers=$($providers.Count) email=$($email.Count)"
    throw "No verified login form in $label"
}
if ($env:CHECK_LOGIN_CANCEL -eq 'true') {
    . "$PSScriptRoot/draft-editor.ps1"
    $draft = 'unsent login draft 276'
    Test-Editor 'ClassicChat' $draft -WriteDraft
    Test-LoginEntry $Owner.MainWindowHandle 'main' -Cancel
    Test-Editor 'ClassicChat' $draft
    Write-Host 'PASS main login cancellation preserves draft'
}
if ($env:CHECK_LOGIN_CANCEL -ne 'true' -or $env:LOGIN_WINDOW -eq 'main') {
    Test-LoginEntry $Owner.MainWindowHandle 'main'
}
if ($env:LOGIN_WINDOW -eq 'main') { return }
$launcher = Start-Process -FilePath $Owner.Path -ArgumentList '--open-companion' -WindowStyle Hidden -PassThru
if (!$launcher.WaitForExit(10000) -or $launcher.ExitCode -ne 0) { throw 'Companion command failed' }
$miniWindow = [AndCondition]::new(
    [PropertyCondition]::new([AutomationElement]::ProcessIdProperty,$Owner.Id),
    [PropertyCondition]::new([AutomationElement]::NameProperty,'Mini Chat'))
for ($attempt=0;$attempt -lt 40;$attempt++) {
    $mini = [AutomationElement]::RootElement.FindFirst([TreeScope]::Children,$miniWindow)
    if ($mini -and !$mini.Current.IsOffscreen) { break }
    Start-Sleep -Milliseconds 250
}
if (!$mini -or $mini.Current.IsOffscreen) { throw 'Visible companion not found' }
if ($env:CHECK_LOGIN_CANCEL -eq 'true') {
    $draft = 'unsent companion draft 584'
    Test-Editor 'Mini Chat' $draft -WriteDraft
    Test-LoginEntry ([IntPtr]$mini.Current.NativeWindowHandle) 'mini' -Cancel
    Test-Editor 'Mini Chat' $draft
    Write-Host 'PASS companion login cancellation preserves draft'
}
Test-LoginEntry ([IntPtr]$mini.Current.NativeWindowHandle) 'mini'
