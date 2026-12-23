# Run in a child scope with an isolated WebView2 profile.
$ErrorActionPreference = 'Stop'
$name = 'io.github.stack1245.classicchat.dual' + [guid]::NewGuid().ToString('N')
$oldId = $env:CLASSICCHAT_DUAL_ID
$oldData = $env:WEBVIEW2_USER_DATA_FOLDER
$profiles = foreach ($base in @($env:APPDATA, $env:LOCALAPPDATA)) {
    $path = Join-Path $base $name
    if (Test-Path -LiteralPath $path) { throw 'Profile already exists' }
    $path
}
try {
    $env:CLASSICCHAT_DUAL_ID = $name
    $env:WEBVIEW2_USER_DATA_FOLDER = $profiles[1]
    cargo test --manifest-path "$PSScriptRoot/../src-tauri/Cargo.toml" --locked placement::dual_screen -- --ignored --exact --nocapture
    if ($LASTEXITCODE) { throw 'Dual display verification failed' }
} finally {
    $env:CLASSICCHAT_DUAL_ID = $oldId
    $env:WEBVIEW2_USER_DATA_FOLDER = $oldData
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
