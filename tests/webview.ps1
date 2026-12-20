# Start only a fresh, temporary WebView2 profile. No existing app instance is used.
$ErrorActionPreference = 'Stop'
if (Get-Process classicchat -ErrorAction Ignore) { throw 'Close the existing instance before testing.' }
$exe = (Resolve-Path "$PSScriptRoot/../src-tauri/target/release/classicchat.exe").Path
$dir = Join-Path ([IO.Path]::GetTempPath()) ('ClassicChatQA-' + [guid]::NewGuid().ToString('N'))
$oldDir = $env:WEBVIEW2_USER_DATA_FOLDER
$oldArgs = $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS
try {
    $env:WEBVIEW2_USER_DATA_FOLDER = $dir
    $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = '--remote-debugging-port=0 --remote-debugging-address=127.0.0.1'
    $app = Start-Process $exe -WindowStyle Hidden -PassThru
    $file = Join-Path $dir 'EBWebView/DevToolsActivePort'
    for ($i = 0; $i -lt 80 -and !(Test-Path $file); $i++) {
        if ($app.HasExited) { throw 'Test app exited' }
        Start-Sleep -Milliseconds 250
    }
    $port = [int](Get-Content -LiteralPath $file -First 1)
    $marker = [guid]::NewGuid().ToString('N')
    node "$PSScriptRoot/webview.js" $port $marker write
    if ($LASTEXITCODE) { throw 'WebView checks failed' }
    Start-Sleep 2
    Stop-Process -InputObject $app
    $app.WaitForExit()
    Start-Sleep 4
    $stamp = (Get-Item $file -ErrorAction Ignore).LastWriteTimeUtc
    $app = Start-Process $exe -WindowStyle Hidden -PassThru
    for ($i=0; $i -lt 80; $i++) {
        if ($app.HasExited) { throw 'Relaunch failed' }
        if ((Test-Path $file) -and (Get-Item $file).LastWriteTimeUtc -ne $stamp) { break }
        Start-Sleep -Milliseconds 250
    }
    $port = [int](Get-Content -LiteralPath $file -First 1)
    node "$PSScriptRoot/webview.js" $port $marker verify
    if ($LASTEXITCODE) { throw 'Profile check failed' }
} finally {
    $env:WEBVIEW2_USER_DATA_FOLDER = $oldDir
    $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = $oldArgs
    if ($app -and !$app.HasExited) {
        Stop-Process -InputObject $app
        $app.WaitForExit()
    }
    if ((Test-Path $dir) -and [IO.Path]::GetDirectoryName($dir) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and (Split-Path $dir -Leaf) -match '^ClassicChatQA-[a-f0-9]{32}$') {
        Start-Sleep 3
        Add-Type -AssemblyName Microsoft.VisualBasic
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dir,'OnlyErrorDialogs','SendToRecycleBin')
    }
}
