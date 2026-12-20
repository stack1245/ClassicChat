[CmdletBinding()]
param([string]$Directory = "$PSScriptRoot/../dist")
$ErrorActionPreference = 'Stop'
$version = (Get-Content "$PSScriptRoot/../package.json" -Raw | ConvertFrom-Json).version
$files = @("ClassicChat-$version-x64.exe", "ClassicChat-$version-arm64.exe", "ClassicChat_${version}_universal.dmg")
$lines = foreach ($name in $files) {
    $file = Get-Item -LiteralPath (Join-Path $Directory $name)
    if ($file.Length -lt 1MB) { throw "Unexpected size for $name" }
    if ($file.Extension -eq '.exe' -and $file.VersionInfo.ProductVersion.TrimEnd() -ne $version) {
        throw "Unexpected installer version for $name"
    }
    $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $name"
}
$folder = New-Item -ItemType Directory -Path (Join-Path $Directory "v$version") -Force
foreach ($name in $files) {
    $target = Join-Path $folder.FullName $name
    if (Test-Path -LiteralPath $target) {
        if ((Get-FileHash $target).Hash -ne (Get-FileHash (Join-Path $Directory $name)).Hash) {
            throw "Previous candidate differs at $target"
        }
    } else {
        Copy-Item -LiteralPath (Join-Path $Directory $name) -Destination $target
    }
}
$manifest = Join-Path $folder.FullName 'SHA256SUMS.txt'
$lines | Set-Content -LiteralPath $manifest -Encoding ascii
foreach ($line in Get-Content -LiteralPath $manifest) {
    $digest, $name = $line -split '  ', 2
    if ((Get-FileHash -LiteralPath (Join-Path $folder.FullName $name)).Hash -ne $digest) { throw "Hash mismatch for $name" }
    $line
}
