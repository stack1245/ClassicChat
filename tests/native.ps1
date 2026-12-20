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
    foreach ($pass in 1,2) {
        if ($pass -eq 2) { $env:CLASSICCHAT_TEST_RESTART = '1' }
        cargo test --manifest-path "$PSScriptRoot/../src-tauri/Cargo.toml" --features tauri/custom-protocol native_windows -- --ignored --nocapture
        if ($LASTEXITCODE) { throw "Desktop pass $pass failed" }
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
