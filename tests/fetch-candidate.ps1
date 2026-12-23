$ErrorActionPreference = 'Stop'
$pin = $null
if ($env:GITHUB_EVENT_NAME -eq 'push' -and $env:GITHUB_REF -eq 'refs/heads/main' -and
    $env:GITHUB_WORKFLOW -in 'Windows candidate login','Windows candidate menus','Cross-platform candidate upgrades') {
    $pin = Get-Content "$PSScriptRoot/candidate.json" -Raw | ConvertFrom-Json
    if ($pin.head_sha -cnotmatch '^[0-9a-f]{40}$') { throw 'Invalid pinned revision' }
    $env:SOURCE_RUN = $pin.run_id
    $env:ZIP_SHA = $pin.archive_sha256
    if ($env:SOURCE_RUN -notmatch '^[0-9]+$') { throw 'Invalid pinned run' }
    "SOURCE_RUN=$env:SOURCE_RUN" >> $env:GITHUB_ENV
}
if ($env:SOURCE_RUN -notmatch '^[0-9]+$' -or $env:ZIP_SHA -notmatch '^[a-f0-9]{64}$') { throw 'Invalid inputs' }
$headers = @{Authorization="Bearer $env:GH_TOKEN"}
$url = "$env:GITHUB_API_URL/repos/$env:GITHUB_REPOSITORY/actions/runs/$env:SOURCE_RUN"
$run = Invoke-RestMethod $url -Headers $headers
if ($run.path -ne '.github/workflows/candidate.yml' -or $run.event -notin 'workflow_dispatch','push' -or
    $run.head_branch -ne 'main' -or $run.head_repository.full_name -ne $env:GITHUB_REPOSITORY -or
    $run.conclusion -ne 'success') { throw 'Expected successful candidate from main' }
if ($pin -and $run.head_sha -cne $pin.head_sha) { throw 'Unexpected candidate revision' }
$art = @((Invoke-RestMethod "$url/artifacts" -Headers $headers).artifacts |
    Where-Object name -eq "ClassicChat-candidate-$($run.head_sha)")
if ($art.Count -ne 1 -or $art[0].expired -or $art[0].digest -ne "sha256:$env:ZIP_SHA") { throw 'Wrong candidate archive' }
$zip = Join-Path $env:RUNNER_TEMP 'candidate.zip'
Invoke-WebRequest $art[0].archive_download_url -Headers $headers -OutFile $zip
if ((Get-FileHash $zip).Hash -ne $env:ZIP_SHA) { throw 'ZIP digest mismatch' }
Expand-Archive $zip -DestinationPath dist
$lines = @(Get-Content dist/SHA256SUMS.txt)
$names = @('ClassicChat-1.0.0-x64.exe','ClassicChat-1.0.0-arm64.exe','ClassicChat_1.0.0_universal.dmg')
if ($lines.Count -ne $names.Count) { throw 'Unexpected manifest' }
foreach ($name in $names) {
  $hash = (Get-FileHash "dist/$name").Hash.ToLowerInvariant()
  if ($lines -cnotcontains "$hash  $name") { throw "Unexpected digest for $name" }
  Write-Host "$hash  $name"
}
$index = if ($IsMacOS) { 2 } elseif ($env:RUNNER_ARCH -eq 'ARM64') { 1 } else { 0 }
$digest = (Get-FileHash "dist/$($names[$index])").Hash.ToLowerInvariant()
"PACKAGE_SHA=$digest" >> $env:GITHUB_ENV
