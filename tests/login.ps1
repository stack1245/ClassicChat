using namespace System.Windows.Automation
param([Parameter(Mandatory)][System.Diagnostics.Process]$Owner)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') {
    throw 'Requires a fresh hosted Windows desktop'
}
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
function Test-LoginEntry($window, $label) {
    $root = [AutomationElement]::FromHandle($window)
    $controls = [OrCondition]::new(
        [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Button),
        [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Hyperlink),
        [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Edit))
    $clicked = $false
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
            if ($clicked -and $email.Count -and 'Continue with Google' -in $providers -and 'Continue with Apple' -in $providers) {
                $bounds = $root.Current.BoundingRectangle
                foreach ($control in $visible) {
                    if ($control.Current.Name -in $providers -or $control -in $email) {
                        $box = $control.Current.BoundingRectangle
                        if ($box.IsEmpty -or !$bounds.Contains($box)) { throw "Clipped login control in $label" }
                    }
                }
                Write-Host "PASS $label email entry and provider controls $($providers -join ', ')"
                return
            }
            if (!$clicked) {
                $login = $visible | Where-Object { $_.Current.Name -eq 'Log in' } | Select-Object -First 1
                if ($login) {
                    $login.GetCurrentPattern([InvokePattern]::Pattern).Invoke()
                    $clicked = $true
                    Write-Host "PASS $label invoked Log in"
                }
            }
        } catch [ElementNotAvailableException] { continue }
    }
    Write-Host "Entry diagnostics $label clicked=$clicked visible=$($visible.Count) providers=$($providers.Count) email=$($email.Count)"
    throw "No verified login form in $label"
}
Test-LoginEntry $Owner.MainWindowHandle 'main'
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
Test-LoginEntry ([IntPtr]$mini.Current.NativeWindowHandle) 'mini'
