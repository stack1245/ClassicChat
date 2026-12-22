param([switch]$DraftOnly,[switch]$SelectionOnly)
$ErrorActionPreference = 'Stop'
if (($DraftOnly -or $SelectionOnly) -and ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true')) {
    throw 'Draft test requires a hosted desktop'
}
$env:CLASSICCHAT_TEST_ID = [guid]::NewGuid().ToString('N')
$env:CLASSICCHAT_TEST_RESTART = $null
$name = 'io.github.stack1245.classicchat.qa' + $env:CLASSICCHAT_TEST_ID
$profiles = foreach ($root in @($env:APPDATA,$env:LOCALAPPDATA)) {
    $path = Join-Path $root $name
    if (Test-Path -LiteralPath $path) { throw 'Test profile exists' }
    $path
}
try {
    $oldDraft = $env:CLASSICCHAT_DRAFT_TEST
    $env:CLASSICCHAT_DRAFT_TEST = $null
    $oldArgs = $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS
    $oldData = $env:WEBVIEW2_USER_DATA_FOLDER
    $env:WEBVIEW2_USER_DATA_FOLDER = $profiles[1]
    $passes = if ($SelectionOnly) { -1 } elseif ($DraftOnly) { 0 } else { 1..6 }
    foreach ($pass in $passes) {
        if ($pass -eq -1) { $env:CLASSICCHAT_DRAFT_TEST = 'selection' }
        if ($pass -eq 0) { $env:CLASSICCHAT_DRAFT_TEST = '1' }
        $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = $null
        if ($pass -eq 2) { $env:CLASSICCHAT_TEST_RESTART = '1' }
        if ($pass -in 3,4) {
            $env:CLASSICCHAT_TEST_RESTART = 'offscreen'
            $file = Join-Path $profiles[0] '.window-state.json'
            $state = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
            foreach ($window in @($state.main,$state.mini)) {
                $window.x = -20000
                $window.y = -15000
            }
            if ($pass -eq 4) {
                Add-Type -AssemblyName System.Windows.Forms
                $edge = [System.Windows.Forms.Screen]::AllScreens |
                    Sort-Object { $_.WorkingArea.Right } -Descending | Select-Object -First 1
                foreach ($window in @($state.main,$state.mini)) {
                    $window.x = $edge.WorkingArea.Right - 1
                    $window.y = $edge.WorkingArea.Top + 40
                }
            }
            $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $file
        }
        if ($pass -eq 5) {
            $env:CLASSICCHAT_TEST_RESTART = 'legacy'
            $file = Join-Path $profiles[0] 'settings.json'
            @{
                version=1; shortcut='Ctrl+Alt+F10'; shortcutEnabled=$false
                classicMode=$true; alwaysOnTop=$true; launcherTarget='main'
                closeToTray=$false; startHidden=$true
            } | ConvertTo-Json | Set-Content -LiteralPath $file
            $before = (Get-FileHash -LiteralPath $file).Hash
        }
        if ($pass -eq 6) { $env:CLASSICCHAT_TEST_RESTART = 'logout' }
        cargo test --manifest-path "$PSScriptRoot/../src-tauri/Cargo.toml" --features tauri/custom-protocol native_windows -- --ignored --nocapture
        if ($LASTEXITCODE) { throw "Desktop pass $pass failed" }
        if ($pass -eq 5 -and (Get-FileHash -LiteralPath $file).Hash -ne $before) {
            throw 'Legacy configuration changed'
        }
        Start-Sleep 3
    }
} finally {
    $env:CLASSICCHAT_DRAFT_TEST = $oldDraft
    $env:WEBVIEW2_USER_DATA_FOLDER = $oldData
    $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = $oldArgs
    $env:CLASSICCHAT_TEST_ID = $null
    $env:CLASSICCHAT_TEST_RESTART = $null
    Start-Sleep 3
    Add-Type -AssemblyName Microsoft.VisualBasic
    foreach ($path in $profiles) {
        if (!(Test-Path -LiteralPath $path)) { continue }
        $dir = Get-Item -LiteralPath $path
        if ($dir.Name -ne $name -or $dir.Parent.FullName -notin @($env:APPDATA,$env:LOCALAPPDATA) -or $dir.LinkType) {
            throw 'Unexpected test directory'
        }
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dir.FullName,'OnlyErrorDialogs','SendToRecycleBin')
    }
}
