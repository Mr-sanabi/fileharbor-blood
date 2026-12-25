#Requires -Version 5.1
#Requires -RunAsAdministrator
# Compares the JSON of both scanners on the mounted test volumes, then times them in turn.
# The Rust scanner opens and closes its window by itself in every timed run.
# Exits with code 1 when the JSON differs.
[CmdletBinding()]
param(
    [string]$Rust = (Join-Path $PSScriptRoot '..\.tools\rust-target\release\fileharbor-native-rust.exe'),
    [string]$Blood = (Join-Path $PSScriptRoot '..\out\fileharbor.exe'),
    [int]$Rounds = 10
)

$ErrorActionPreference = 'Stop'
$out = Join-Path (Split-Path $PSScriptRoot) 'out'
$volumes = Get-Content -Raw (Join-Path $out 'volumes.json') | ConvertFrom-Json
$programs = [ordered]@{ rust = (Resolve-Path $Rust).Path; blood = (Resolve-Path $Blood).Path }

function Invoke-Scanner($Program, $Arguments, $Events) {
    $start = [Diagnostics.ProcessStartInfo]::new($Program, $Arguments)
    $start.UseShellExecute = $false
    $start.RedirectStandardError = $true
    if ($Events) { $start.EnvironmentVariables['FILEHARBOR_BENCHMARK_EVENTS'] = $Events }
    $process = [Diagnostics.Process]::Start($start)
    $message = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit(60000)) { $process.Kill(); throw "$Program timed out." }
    if ($process.ExitCode -ne 0) { throw "$Program failed ($($process.ExitCode)): $($message.Result)" }
}

$failed = $false
$cases = [ordered]@{
    small = $volumes.small; 'small-folder' = $volumes.small + 'STORAGE'; large = $volumes.large; 'large-folder' = $volumes.large + 'Group-3\folder-77'
}
foreach ($case in $cases.Keys) {
    $root = $cases[$case]
    # A quoted argument must not end in a backslash.
    $argument = if ($root.EndsWith('\')) { $root } else { "`"$root`"" }
    Invoke-Scanner $programs.rust "--mft-reader ioctl --scan-root $argument --scan-json `"$out\$case-rust.json`""
    Invoke-Scanner $programs.blood "--scan-root $argument --scan-json `"$out\$case-blood.json`""
    Write-Host "== $case ($root)"
    node.exe (Join-Path $PSScriptRoot 'compare.mjs') "$out\$case-rust.json" "$out\$case-blood.json" | Tee-Object -FilePath "$out\$case-compare.txt"
    if ($LASTEXITCODE -ne 0) { $failed = $true }
}

$rows = foreach ($volume in 'small', 'large') {
    foreach ($round in 1..$Rounds) {
        $order = @($programs.Keys)
        if ($round % 2 -eq 0) { [Array]::Reverse($order) }
        foreach ($name in $order) {
            $events = Join-Path $out "events-$volume-$round-$name.jsonl"
            if (Test-Path -LiteralPath $events) { Remove-Item -LiteralPath $events -Confirm:$false }
            $options = if ($name -eq 'rust') { '--mft-reader ioctl ' } else { '' }
            Invoke-Scanner $programs[$name] "$options--scan-root $($volumes.$volume)" $events
            $model = Get-Content -LiteralPath $events | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object event -eq 'model_ready'
            if (-not $model) { throw "No model_ready event in $events." }
            [pscustomobject]@{
                volume = $volume; round = $round; version = $name; files = $model.files; folders = $model.folders
                mft_read = $model.mft_read_ns / 1e6; parse = $model.parse_ns / 1e6; tree = $model.tree_ns / 1e6
                aggregation = $model.aggregation_ns / 1e6; scan = $model.scan_elapsed_ns / 1e6
            }
        }
    }
}
$rows | Export-Csv -LiteralPath (Join-Path $out 'runs.csv') -NoTypeInformation -Encoding UTF8
$summary = foreach ($group in $rows | Group-Object volume, version) {
    foreach ($metric in 'mft_read', 'parse', 'tree', 'aggregation', 'scan') {
        $values = @($group.Group | ForEach-Object { $_.$metric } | Sort-Object)
        $middle = [int][Math]::Floor($values.Count / 2)
        $median = if ($values.Count % 2) { $values[$middle] } else { ($values[$middle - 1] + $values[$middle]) / 2 }
        [pscustomobject]@{
            volume = $group.Group[0].volume; version = $group.Group[0].version; metric = $metric
            median_ms = [Math]::Round($median, 3); min_ms = [Math]::Round($values[0], 3); max_ms = [Math]::Round($values[-1], 3)
        }
    }
}
$summary | Export-Csv -LiteralPath (Join-Path $out 'summary.csv') -NoTypeInformation -Encoding UTF8
$summary | Format-Table | Out-String | Write-Host
if ($failed) {
    Write-Host 'The JSON differs. See the *-compare.txt files.'
    exit 1
}
exit 0
