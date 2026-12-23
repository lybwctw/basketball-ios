# Run in PowerShell 7 after pushing the iOS changes to main.
$ErrorActionPreference = 'Stop'
$sha = git -C $PSScriptRoot rev-parse HEAD
if ($LASTEXITCODE -ne 0) { throw 'Missing local commit' }
$repo = 'lybwctw/basketball-ios'
$api = "https://api.github.com/repos/$repo/actions"
$credential = "protocol=https`nhost=github.com`npath=$repo.git`n`n" | git credential fill
$secret = $credential | Where-Object { $_.StartsWith('password=') } | Select-Object -First 1
if (!$secret) { throw 'Sign in to GitHub with Git Credential Manager first.' }
$headers = @{Authorization = 'Bearer ' + $secret.Substring(9)}
$deadline = (Get-Date).AddMinutes(25)
do {
    $runs = Invoke-RestMethod "$api/workflows/build-ios.yml/runs?head_sha=$sha&per_page=5" -Headers $headers
    $run = $runs.workflow_runs | Select-Object -First 1
    if ($run.status -eq 'completed') { break }
    if ((Get-Date) -gt $deadline) { throw "Timed out waiting for $sha" }
    Write-Host "Build $($run.id) $($run.status)"
    Start-Sleep -Seconds 15
} while ($true)
if ($run.conclusion -ne 'success') { throw "Build failed: $($run.html_url)" }
$artifacts = (Invoke-RestMethod "$api/runs/$($run.id)/artifacts" -Headers $headers).artifacts
$folder = Join-Path $PSScriptRoot "build/$($sha.Substring(0,7))-$($run.id)"
New-Item -ItemType Directory -Force -Path $folder | Out-Null
foreach ($kind in 'unsigned','previews') {
    $artifact = $artifacts | Where-Object { $_.name -eq "BasketballCamera-$kind" -and !$_.expired }
    if (@($artifact).Count -ne 1) { throw "Missing or ambiguous artifact: $kind" }
    $zip = Join-Path $folder "$kind.zip"
    Invoke-WebRequest "$api/artifacts/$($artifact.id)/zip" -Headers $headers -OutFile $zip
    if ($artifact.digest -and "sha256:$((Get-FileHash $zip).Hash)" -ne $artifact.digest) { throw "Digest mismatch: $kind" }
    Expand-Archive -LiteralPath $zip -DestinationPath $folder -Force
    Remove-Item -LiteralPath $zip
}
foreach ($file in 'BasketballCamera-unsigned.ipa','portrait.png','landscape.png') {
    $item = Get-Item -LiteralPath (Join-Path $folder $file)
    if (!$item.Length) { throw "Empty file: $file" }
    Write-Host $item.FullName $item.Length
}
