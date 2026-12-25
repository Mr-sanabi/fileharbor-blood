#Requires -Version 5.1
# Fetches the packages, then checks, lints, tests and builds out\fileharbor.exe and
# out\fileharbor-gui.exe. Stops at the first failure.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot '.tools\winsdk\sdk\include'))) {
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
Push-Location -LiteralPath $PSScriptRoot
try {
    . .\scripts\env.ps1
    Invoke-Blood pkg fetch
    Invoke-Blood check
    # Without names, lint also reports on the packages in .blood\pkgs.
    Invoke-Blood lint --format=compact fileharbor
    Invoke-Blood lint --format=compact fileharbor.gui
    Invoke-Blood test
    New-Item -ItemType Directory -Force out | Out-Null
    Invoke-Blood build fileharbor.main -o out\fileharbor.exe
    $window = Join-Path $PSScriptRoot 'out\fileharbor-gui.exe'
    Invoke-Blood build fileharbor.gui.main -o $window
    [Finish]::Subsystem($window)
    [Finish]::Icon($window, (Join-Path $PSScriptRoot 'gui\assets\fileharbor-blood.ico'))
    Write-Host 'Built out\fileharbor.exe and out\fileharbor-gui.exe'
} finally {
    Pop-Location
    $env:BLOOD_CC, $env:PATH, $env:LIB, $env:INCLUDE = $before
}
