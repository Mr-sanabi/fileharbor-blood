#Requires -Version 5.1
#Requires -RunAsAdministrator
# Creates out\small.vhdx and out\large.vhdx, fills them and mounts them read-only.
# -Remove unmounts and deletes these two files and nothing else.
[CmdletBinding()]
param([switch]$Remove)

$ErrorActionPreference = 'Stop'
$out = Join-Path (Split-Path $PSScriptRoot) 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$state = Join-Path $out 'volumes.json'
$images = [ordered]@{ small = 2048; large = 4096 }

if ($Remove) {
    foreach ($name in $images.Keys) {
        $image = Join-Path $out "$name.vhdx"
        if (Test-Path -LiteralPath $image) {
            Dismount-DiskImage -ImagePath $image | Out-Null
            Remove-Item -LiteralPath $image -Confirm:$false
        }
    }
    if (Test-Path -LiteralPath $state) { Remove-Item -LiteralPath $state -Confirm:$false }
    return
}

function Get-FreeLetter {
    $used = [IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name[0] }
    foreach ($letter in [char[]]'STUVWXYRQPONM') { if ($used -notcontains $letter) { return $letter } }
    throw 'No free drive letter.'
}

function Get-ImageDisk($Image) {
    $number = (Get-DiskImage -ImagePath $Image).Number
    if ($null -eq $number) { throw "$Image is not attached." }
    $disk = Get-Disk -Number $number
    if ($disk.BusType -ne 'File Backed Virtual' -or $disk.IsBoot -or $disk.IsSystem) { throw "Disk $number is not a virtual test disk." }
    $disk
}

Add-Type -Path (Join-Path $PSScriptRoot 'fixture.cs')
$volumes = [ordered]@{}
foreach ($name in $images.Keys) {
    $image = Join-Path $out "$name.vhdx"
    if (Test-Path -LiteralPath $image) { throw "$image already exists. Run make-volumes.ps1 -Remove first." }
    $script = Join-Path $out 'diskpart.txt'
    "create vdisk file=`"$image`" maximum=$($images[$name]) type=expandable" | Out-File -LiteralPath $script -Encoding ascii
    $text = diskpart.exe /s $script
    if ($LASTEXITCODE -ne 0) { throw ($text -join "`n") }
    Remove-Item -LiteralPath $script -Confirm:$false
    try {
        Mount-DiskImage -ImagePath $image | Out-Null
        $disk = Get-ImageDisk $image
        if ($disk.PartitionStyle -ne 'RAW') { throw 'The new disk is not empty.' }
        Initialize-Disk -Number $disk.Number -PartitionStyle GPT
        $partition = New-Partition -DiskNumber $disk.Number -UseMaximumSize
        $partition | Format-Volume -FileSystem NTFS -AllocationUnitSize 4096 -NewFileSystemLabel "fh-$name" -Confirm:$false | Out-Null
        $letter = Get-FreeLetter
        Set-Partition -DiskNumber $disk.Number -PartitionNumber $partition.PartitionNumber -NewDriveLetter $letter
        $root = "${letter}:\"
        $clock = [Diagnostics.Stopwatch]::StartNew()
        if ($name -eq 'small') {
            [Fixture]::Small($root)
            cmd.exe /c mklink /J "${root}junction" "${root}plain" | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'mklink failed.' }
            compact.exe /c /exe:xpress4k "${root}storage\wof.txt" | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'compact failed.' }
        } else {
            [Fixture]::Large($root)
        }
        Write-Host "$name filled in $([int]$clock.Elapsed.TotalSeconds) s"
        Write-VolumeCache -DriveLetter $letter
    } finally {
        Dismount-DiskImage -ImagePath $image | Out-Null
    }
    # From here on Windows cannot write to the volume either.
    Mount-DiskImage -ImagePath $image -Access ReadOnly | Out-Null
    $volume = $null
    for ($attempt = 0; -not $volume -and $attempt -lt 40; $attempt++) {
        Start-Sleep -Milliseconds 250
        $volume = Get-ImageDisk $image | Get-Partition | Where-Object Type -eq 'Basic' | Get-Volume | Where-Object FileSystem -eq 'NTFS'
    }
    if (-not $volume) { throw "The NTFS volume of $image did not appear." }
    $letter = $volume.DriveLetter
    if (-not $letter) {
        $letter = Get-FreeLetter
        mountvol.exe "${letter}:\" $volume.Path
        if ($LASTEXITCODE -ne 0) { throw 'mountvol failed.' }
    }
    $volumes[$name] = "${letter}:\"
    Write-Host "$name is mounted read-only at ${letter}:\"
}
$volumes | ConvertTo-Json | Out-File -LiteralPath $state -Encoding ascii
