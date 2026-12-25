#Requires -Version 5.1
# Checks, lints, tests and builds out\fileharbor.exe. Stops at the first failure.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot '.tools\winsdk'))) {
    Write-Host 'build.ps1: The build tools are missing. Run .\setup.ps1 first.' -ForegroundColor Red
    exit 1
}

function Invoke-Blood {
    Write-Host "> blood $args"
    blood @args
    if ($LASTEXITCODE -ne 0) {
        Write-Host "build.ps1: blood $($args[0]) failed." -ForegroundColor Red
        exit 1
    }
}

$before = $env:BLOOD_CC, $env:PATH, $env:LIB
Push-Location -LiteralPath $PSScriptRoot
try {
    . .\env.ps1
    Invoke-Blood check
    Invoke-Blood lint
    Invoke-Blood test
    New-Item -ItemType Directory -Force out | Out-Null
    Invoke-Blood build fileharbor.main -o out\fileharbor.exe
} finally {
    Pop-Location
    $env:BLOOD_CC, $env:PATH, $env:LIB = $before
}
