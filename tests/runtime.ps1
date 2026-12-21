using namespace System.Windows.Automation
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') {
    throw 'Disposable Windows runner required'
}
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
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
    $buttons = $dialog.FindAll([TreeScope]::Descendants,[PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Button))
    Write-Host "Dialog actions $($buttons.Current.Name -join ', ')"
    $confirm = @($buttons | Where-Object { $_.Current.Name -in 'OK','확인' })
    if ($confirm.Count -ne 1) { throw 'Expected a single confirmation action' }
    $confirm[0].GetCurrentPattern([InvokePattern]::Pattern).Invoke()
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
