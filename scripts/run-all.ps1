#Requires -Version 5.1
#Requires -RunAsAdministrator
# One elevated run: create the volumes unless they are mounted, compare the JSON and measure.
# Exits with code 1 after an error or when the JSON differs.
$ErrorActionPreference = 'Stop'
$code = 1
$out = Join-Path (Split-Path $PSScriptRoot) 'out'
New-Item -ItemType Directory -Force $out | Out-Null
Start-Transcript -LiteralPath (Join-Path $out 'run-all.log') | Out-Null
try {
    if (-not (Test-Path -LiteralPath (Join-Path $out 'volumes.json'))) { & (Join-Path $PSScriptRoot 'make-volumes.ps1') }
    & (Join-Path $PSScriptRoot 'measure.ps1')
    $code = $LASTEXITCODE
} catch {
    Write-Host "FAILED: $_"
    Write-Host $_.ScriptStackTrace
} finally {
    Stop-Transcript | Out-Null
}
exit $code
