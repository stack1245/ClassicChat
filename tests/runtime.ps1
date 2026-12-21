using namespace System.Windows.Automation
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') {
    throw 'Disposable Windows runner required'
}
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class RuntimePrompt {
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
}
'@
$compiler = Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6/ISCC.exe'
if (!(Test-Path $compiler)) { choco install innosetup -y --no-progress }
$id = [guid]::NewGuid().ToString('N')
$key = "Software\ClassicChatRuntimeTest\$id"
$target = Join-Path $env:RUNNER_TEMP "ClassicChat-$id"
$setup = Join-Path $env:RUNNER_TEMP 'runtime-test.exe'
$source = Get-Content installer/classicchat.iss -Raw
# Redirect only the lookup key. Leave WebView2, Edge and release artifacts intact.
$fixture = $source.Replace('Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}', $key)
if ($fixture -ceq $source) { throw 'Expected runtime lookup missing' }
Set-Content installer/runtime-test.iss $fixture -Encoding utf8BOM
& $compiler /Q "/O$env:RUNNER_TEMP" /Fruntime-test installer/runtime-test.iss
if ($LASTEXITCODE) { throw 'Fixture build failed' }
$options = "/ClassicChatTestId=$id /NORESTART /DIR=""$target"""
$url = 'https://developer.microsoft.com/microsoft-edge/webview2/'
foreach ($language in 'korean','english') {
    $message = if ($language -eq 'korean') { '런타임을 설치한 후 ClassicChat 설치를 다시 실행하십시오.' }
               else { 'then run ClassicChat Setup again.' }
    $process = Start-Process $setup -ArgumentList "$options /LANG=$language" -WindowStyle Hidden -PassThru
    $dialog = $null
    $condition = [PropertyCondition]::new([AutomationElement]::ClassNameProperty,'#32770')
    for ($attempt=0; $attempt -lt 40 -and !$dialog; $attempt++) {
        Start-Sleep -Milliseconds 250
        foreach ($candidate in [AutomationElement]::RootElement.FindAll([TreeScope]::Children,$condition)) {
            $text = ($candidate.FindAll([TreeScope]::Descendants,[Condition]::TrueCondition).Current.Name -join ' ')
            if ($text.Contains('Microsoft Edge WebView2') -and $text.Contains($url) -and $text.Contains($message)) {
                $dialog = $candidate
                break
            }
        }
    }
    if (!$dialog) { throw "Missing $language prerequisite dialog" }
    # Close only the dialog whose localized message and URL were verified.
    $handle = [IntPtr]$dialog.Current.NativeWindowHandle
    if ($handle -eq [IntPtr]::Zero -or ![RuntimePrompt]::PostMessage($handle,0x10,[IntPtr]::Zero,[IntPtr]::Zero)) {
        throw 'Could not close prerequisite message'
    }
    if (!$process.WaitForExit(15000) -or $process.ExitCode -ne 1 -or (Test-Path $target)) {
        throw "Unexpected setup outcome $($process.ExitCode)"
    }
    Write-Host "PASS $language missing runtime instructions and setup cancellation"
}
$null = New-Item "HKCU:\$key" -Force
foreach ($version in '', '0.0.0.0') {
    New-ItemProperty "HKCU:\$key" -Name pv -PropertyType String -Value $version -Force | Out-Null
    $process = Start-Process $setup -ArgumentList "$options /VERYSILENT /SUPPRESSMSGBOXES" -WindowStyle Hidden -PassThru -Wait
    if ($process.ExitCode -ne 1 -or (Test-Path $target)) { throw 'Invalid registration accepted' }
    Write-Host "PASS silent setup rejected registration [$version]"
}
# Positive control using the same redirected HKCU registration and payload.
Set-ItemProperty "HKCU:\$key" -Name pv -Value '130.0.2849.80'
$process = Start-Process $setup -ArgumentList "$options /VERYSILENT /SUPPRESSMSGBOXES" -WindowStyle Hidden -PassThru -Wait
if ($process.ExitCode -ne 0) { throw 'Valid version registration rejected' }
$installed = Join-Path $target 'classicchat.exe'
if ((Get-FileHash $installed).Hash -ne (Get-FileHash src-tauri/target/release/classicchat.exe).Hash) {
    throw 'Installed app does not match the candidate'
}
$process = Start-Process (Join-Path $target 'unins000.exe') -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -WindowStyle Hidden -PassThru -Wait
if ($process.ExitCode -ne 0 -or (Test-Path $installed)) { throw 'Fixture uninstall failed' }
Write-Host 'PASS positive registration, installed app hash and uninstall'
