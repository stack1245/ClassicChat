using namespace System.Windows.Automation
param([Parameter(Mandatory)][System.Diagnostics.Process]$Owner)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') { throw 'Hosted desktop only' }
. "$PSScriptRoot/draft-editor.ps1"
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
