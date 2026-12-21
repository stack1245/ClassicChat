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
            $providers = @($names | Where-Object { $_ -match 'Google|Microsoft|Apple' })
            $email = @($visible | Where-Object {
                $_.Current.ControlType -eq [ControlType]::Edit -and $_.Current.Name -match 'email'
            })
            if ($clicked -and $email.Count -and $providers.Count) {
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
