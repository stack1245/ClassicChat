$ErrorActionPreference = 'Stop'
$env:CLASSICCHAT_TEST_ID = [guid]::NewGuid().ToString('N')
$env:CLASSICCHAT_TEST_RESTART = $null
$name = 'io.github.stack1245.classicchat.qa' + $env:CLASSICCHAT_TEST_ID
$profiles = foreach ($root in @($env:APPDATA,$env:LOCALAPPDATA)) {
    $path = Join-Path $root $name
    if (Test-Path -LiteralPath $path) { throw 'Test profile exists' }
    $path
}
try {
    foreach ($pass in 1,2,3,4) {
        if ($pass -eq 2) { $env:CLASSICCHAT_TEST_RESTART = '1' }
        if ($pass -eq 3) {
            $env:CLASSICCHAT_TEST_RESTART = 'offscreen'
            $file = Join-Path $profiles[0] '.window-state.json'
            $state = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
            foreach ($window in @($state.main,$state.mini)) {
                $window.x = -20000
                $window.y = -15000
            }
            $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $file
        }
        if ($pass -eq 4) {
            $env:CLASSICCHAT_TEST_RESTART = 'legacy'
            $file = Join-Path $profiles[0] 'settings.json'
            @{
                version=1; shortcut='Ctrl+Alt+F10'; shortcutEnabled=$false
                classicMode=$true; alwaysOnTop=$true; launcherTarget='main'
                closeToTray=$false; startHidden=$true
            } | ConvertTo-Json | Set-Content -LiteralPath $file
            $before = (Get-FileHash -LiteralPath $file).Hash
        }
        cargo test --manifest-path "$PSScriptRoot/../src-tauri/Cargo.toml" --features tauri/custom-protocol native_windows -- --ignored --nocapture
        if ($LASTEXITCODE) { throw "Desktop pass $pass failed" }
        if ($pass -eq 4 -and (Get-FileHash -LiteralPath $file).Hash -ne $before) {
            throw 'Legacy configuration changed'
        }
        Start-Sleep 3
    }
} finally {
    $env:CLASSICCHAT_TEST_ID = $null
    $env:CLASSICCHAT_TEST_RESTART = $null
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
