#Requires -Version 5.1
# Checks, lints, tests and builds the window, out\fileharbor-gui.exe. Stops at the first failure.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot '.tools\winsdk\sdk\include'))) {
    Write-Host 'build-gui.ps1: The build tools are missing. Run .\setup.ps1 first.' -ForegroundColor Red
    exit 1
}

function Invoke-Blood {
    Write-Host "> blood $args"
    blood @args
    if ($LASTEXITCODE -ne 0) {
        Write-Host "build-gui.ps1: blood $($args[0]) failed." -ForegroundColor Red
        exit 1
    }
}

function Save-Text([string] $Path, [string] $Text) {
    if ((Test-Path -LiteralPath $Path) -and [IO.File]::ReadAllText($Path) -ceq $Text) { return }
    [IO.File]::WriteAllText($Path, $Text)
}

# The window uses the scanner of the command line program. Blood wants a package of its own for it,
# so gui\scanner is a generated copy. It differs in one word: `shareable` lets the scan run on a
# second thread. All its Windows calls are thread-safe.
function Copy-Scanner([string] $Target) {
    New-Item -ItemType Directory -Force $Target | Out-Null
    foreach ($name in 'record', 'volume', 'index', 'tree', 'scan') {
        $text = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "$name.blood"))
        if ($name -eq 'volume') {
            $shared = $text.Replace('pub extern service Win32', 'pub shareable extern service Win32')
            if ($shared -ceq $text) { throw 'volume.blood: The Windows service was not found.' }
            $text = $shared
        }
        Save-Text (Join-Path $Target "$name.blood") $text
    }
    $package = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'package.blood'))
    Save-Text (Join-Path $Target 'package.blood') ($package -replace '(?m)^    (entry|toolchain):.*\r?\n', '')
}

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;

public static class Finish
{
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr BeginUpdateResourceW(string file, bool delete);
    [DllImport("kernel32", SetLastError = true)]
    static extern bool UpdateResourceW(IntPtr update, IntPtr type, IntPtr name, ushort language, byte[] data, int size);
    [DllImport("kernel32", SetLastError = true)]
    static extern bool EndUpdateResourceW(IntPtr update, bool discard);

    // Mark the program as a window program, so that it opens no console.
    public static void Subsystem(string file)
    {
        byte[] data = File.ReadAllBytes(file);
        int header = BitConverter.ToInt32(data, 0x3c);
        if (data[header] != 'P' || data[header + 1] != 'E') throw new InvalidDataException("Not a program: " + file);
        data[header + 0x5c] = 2;
        File.WriteAllBytes(file, data);
    }

    // Store an .ico file as icon group 1. Its pictures become the icons 1, 2 and so on.
    public static void Icon(string file, string icon)
    {
        byte[] source = File.ReadAllBytes(icon);
        int count = BitConverter.ToUInt16(source, 4);
        byte[] group = new byte[6 + 14 * count];
        Array.Copy(source, group, 6);
        IntPtr update = BeginUpdateResourceW(file, false);
        if (update == IntPtr.Zero) throw new Win32Exception();
        bool done = true;
        for (int at = 0; at < count; at++)
        {
            int entry = 6 + 16 * at;
            byte[] picture = new byte[BitConverter.ToInt32(source, entry + 8)];
            Array.Copy(source, BitConverter.ToInt32(source, entry + 12), picture, 0, picture.Length);
            done &= UpdateResourceW(update, (IntPtr)3, (IntPtr)(at + 1), 0, picture, picture.Length);
            Array.Copy(source, entry, group, 6 + 14 * at, 12);
            group[6 + 14 * at + 12] = (byte)(at + 1);
        }
        done &= UpdateResourceW(update, (IntPtr)14, (IntPtr)1, 0, group, group.Length);
        if (!EndUpdateResourceW(update, !done) || !done) throw new Win32Exception();
    }
}
'@

$before = $env:BLOOD_CC, $env:PATH, $env:LIB, $env:INCLUDE
Push-Location -LiteralPath (Join-Path $PSScriptRoot 'gui')
try {
    . ..\env.ps1
    # The window library has C sources, which need the Windows headers.
    $sdk = Join-Path $PSScriptRoot '.tools\winsdk'
    $env:INCLUDE = (@('crt\include', 'sdk\include\ucrt', 'sdk\include\um', 'sdk\include\shared', 'sdk\include\winrt') | ForEach-Object { Join-Path $sdk $_ }) -join ';'
    Copy-Scanner (Join-Path $PSScriptRoot 'gui\scanner')
    Invoke-Blood check
    Invoke-Blood lint --format=compact fileharbor.gui
    Invoke-Blood test
    $program = Join-Path $PSScriptRoot 'out\fileharbor-gui.exe'
    New-Item -ItemType Directory -Force (Split-Path $program) | Out-Null
    Invoke-Blood build fileharbor.gui.main -o $program
    [Finish]::Subsystem($program)
    [Finish]::Icon($program, (Join-Path $PSScriptRoot 'gui\assets\fileharbor-blood.ico'))
    Write-Host "Built $program"
} finally {
    Pop-Location
    $env:BLOOD_CC, $env:PATH, $env:LIB, $env:INCLUDE = $before
}
