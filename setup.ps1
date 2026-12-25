#Requires -Version 5.1
# Downloads the build tools into .tools. Tools that are already there are left alone.
# -AcceptLicense accepts Microsoft's license without asking, for CI and agents.
[CmdletBinding()]
param([switch]$AcceptLicense)

$ErrorActionPreference = 'Stop'
$license = 'https://go.microsoft.com/fwlink/?LinkId=2086102'
$tools = Join-Path $PSScriptRoot '.tools'
# Everything unfinished stays here, so a folder directly in .tools is always complete.
$temporary = Join-Path $tools 'tmp'
$tar = "$env:SystemRoot\System32\tar.exe"    # not the tar that comes with Git

function Stop-Setup([string]$Message) {
    Write-Host "setup.ps1: $Message" -ForegroundColor Red
    exit 1
}

function Assert-Success([string]$Step) {
    if ($LASTEXITCODE -ne 0) { Stop-Setup "$Step failed with exit code $LASTEXITCODE. Run setup.ps1 again to retry." }
}

function Test-Tool([string]$Name) { Test-Path -LiteralPath (Join-Path $tools $Name) }

function Get-Archive([string]$File, [string]$Url, [string]$Hash) {
    if ((Test-Path -LiteralPath $File) -and (Get-FileHash -LiteralPath $File).Hash -eq $Hash) { return }
    Write-Host "Downloading $Url"
    curl.exe -fLo $File $Url
    Assert-Success "Downloading $File"
    $actual = (Get-FileHash -LiteralPath $File).Hash
    if ($actual -ne $Hash) {
        Remove-Item -LiteralPath $File
        Stop-Setup "$File has the wrong SHA-256 and was deleted.`n  expected $Hash`n  received $actual"
    }
}

# Files in Blood can be deeper than the 260 characters that Remove-Item handles in PowerShell 5.1.
function Remove-Folder([string]$Path) { [IO.Directory]::Delete("\\?\$Path", $true) }

# An empty folder in .tools\tmp to unpack into.
function New-Stage([string]$Name) {
    if (Test-Path -LiteralPath $Name) { Remove-Folder (Join-Path $temporary $Name) }
    New-Item -ItemType Directory $Name | Out-Null
}

function Complete-Tool([string]$Name) {
    Move-Item -LiteralPath $Name -Destination $tools
    Write-Host "Installed .tools\$Name"
}

$missing = @('blood', 'llvm', 'xwin', 'winsdk' | Where-Object { -not (Test-Tool $_) })

# Blood 0.0.22 cannot build in a deep folder unless Windows allows long paths.
if ($PSScriptRoot.Length -gt 100) {
    Stop-Setup "The path to this folder has $($PSScriptRoot.Length) characters, and the build needs 100 or fewer. Move the repository to a shorter path."
}
if (-not (Get-Command node -CommandType Application -ErrorAction SilentlyContinue)) {
    Stop-Setup 'Node.js was not found. Install version 22.15 or newer from https://nodejs.org.'
}
node -e 'process.exit(require(`zlib`).createZstdDecompress ? 0 : 1)'
if ($LASTEXITCODE -ne 0) {
    Stop-Setup "Node.js $(node --version) cannot unpack LLVM. Install version 22.15 or newer (23.8 or newer for 23.x) from https://nodejs.org."
}
$needed = if ($missing -contains 'llvm') { 7 } elseif ($missing -contains 'winsdk') { 3 } elseif ($missing) { 1 } else { 0 }
$free = (Get-Item -LiteralPath $PSScriptRoot).PSDrive.Free
if ($null -ne $free -and $free -lt $needed * 1GB) {
    Stop-Setup ('Not enough disk space: {0:N1} GB free, {1} GB needed.' -f ($free / 1GB), $needed)
}

if ($missing -contains 'winsdk' -and -not $AcceptLicense) {
    Write-Host "xwin will download the MSVC libraries and the Windows SDK from Microsoft. Read the license first:`n  $license"
    $answer = try { Read-Host 'Do you accept it? [y/N]' } catch { '' }
    if ($answer -notmatch '^\s*y(es)?\s*$') { Stop-Setup 'The license was not accepted, so nothing was installed. In CI, pass -AcceptLicense.' }
}

New-Item -ItemType Directory -Force $temporary | Out-Null
Push-Location -LiteralPath $temporary
try {
    if ($missing -contains 'blood') {
        Get-Archive blood.zip 'https://github.com/anomalyco/blood/releases/download/v0.0.22/blood-0.0.22-windows-x86_64.zip' '52292dd17861f8f33edab7b8f395e52487d184c5da01c6e2392d2cb2132cfbff'
        New-Stage blood
        & $tar -xf blood.zip -C blood
        Assert-Success 'Unpacking Blood'
        Complete-Tool blood
        Remove-Item blood.zip
    }
    if ($missing -contains 'llvm') {
        Get-Archive llvm.tar.zst 'https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.7/clang%2Bllvm-23.1.7-x86_64-pc-windows-msvc.tar.zst' '525654af41500b4ead89a02f1657d23fc1351ffb3950a936155fd19bf77c5322'
        New-Stage llvm
        Write-Host 'Unpacking LLVM'
        # The tar in Windows cannot read this .zst: its window is too large.
        node -e 'const z=require(`zlib`),f=require(`fs`);f.createReadStream(`llvm.tar.zst`).pipe(z.createZstdDecompress({params:{[z.constants.ZSTD_d_windowLogMax]:31}})).pipe(f.createWriteStream(`llvm.tar`))'
        Assert-Success 'Decompressing LLVM'
        & $tar -xf llvm.tar -C llvm --strip-components=1 '*/bin/clang.exe' '*/bin/lld-link.exe' '*/lib/clang/*'
        Assert-Success 'Unpacking LLVM'
        Complete-Tool llvm
        Remove-Item llvm.tar, llvm.tar.zst
    }
    if ($missing -contains 'xwin') {
        Get-Archive xwin.tar.gz 'https://github.com/Jake-Shadle/xwin/releases/download/0.10.0/xwin-0.10.0-x86_64-pc-windows-msvc.tar.gz' '96e83665ef5c1406aabd0be603a8d08e67e604f36fda630b6807ee948a614e26'
        New-Stage xwin
        & $tar -xf xwin.tar.gz -C xwin --strip-components=1
        Assert-Success 'Unpacking xwin'
        Complete-Tool xwin
        Remove-Item xwin.tar.gz
    }
    if ($missing -contains 'winsdk') {
        New-Stage winsdk
        Write-Host 'Downloading the MSVC libraries and the Windows SDK'
        ..\xwin\xwin.exe --accept-license --arch x86_64 --cache-dir xwin-cache splat --disable-symlinks --preserve-ms-arch-notation --output winsdk
        Assert-Success 'xwin'
        Complete-Tool winsdk
    }
} finally {
    Pop-Location
}
Remove-Folder $temporary
Write-Host 'The tools are ready. Run .\build.ps1 next.'
