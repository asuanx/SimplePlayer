$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
& "$PSScriptRoot/core.ps1"
python -X utf8 Scripts/verify.py
if ($LASTEXITCODE) { throw 'Repository checks failed' }
python -X utf8 Scripts/media_check.py
if ($LASTEXITCODE) { throw 'Media check failed' }
$bash = Join-Path (Split-Path (Split-Path (Get-Command git).Source)) "bin/bash.exe"
if (!(Test-Path $bash)) { $bash = (Get-Command bash).Source }
foreach ($file in Get-ChildItem Scripts/*.sh) {
    & $bash -n $file.FullName
    if ($LASTEXITCODE) { throw "Shell syntax failed: $file" }
}
if (Test-Path .local/actionlint.exe) { & .local/actionlint.exe }
elseif (Get-Command actionlint -ErrorAction SilentlyContinue) { actionlint }
else { Write-Warning "actionlint not installed. Workflow lint skipped." }
if ($LASTEXITCODE) { throw "actionlint failed" }
if (Test-Path -LiteralPath .git) {
    git diff --check
    if ($LASTEXITCODE) { throw 'Whitespace errors' }
} else {
    Write-Output 'Source archive without .git; Git diff check not applicable.'
}
Write-Output 'Local checks completed. Xcode results are separate.'
