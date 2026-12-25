# Report: the FileHarbor scanner in Blood

December 2026. Blood 0.0.22 on Windows x64 (experimental), compared with FileHarbor commit `d8b0239` built by rustc 1.92.0 for `x86_64-pc-windows-gnu`.

The goal was to port the scanner core, check that it gives the same result, and compare it with the original fairly. Porting stopped at the scanner: no interface, no optimization, no polish. The window in `gui` was added later, and this report does not cover it.

## What was ported

| Rust | Blood | Contents |
|---|---|---|
| `scan/record.rs` | `record.blood` | MFT records, fixups, attributes, runlists |
| `scan.rs` | `index.blood`, `tree.blood`, `scan.blood` | Index, tree, totals, hard links, incomplete sizes |
| `scan/volume.rs` | `volume.blood` | Win32 calls and reading through the IOCTL |
| `main.rs`, `benchmark.rs` | `json.blood`, `main.blood` | JSON, command line, stage timings |

Raw MFT reading, scan cancellation and the `--mft-reader` option were left out.

## Tests

There are 41 tests:

- All 6 from `record.rs`, all 17 from `scan.rs`, the JSON test from `main.rs`, and those from `volume.rs` that do not concern raw reading.
- New tests for damaged records: truncation at every length, any single changed byte, and random damage from 8 seeds. Each case must end in a decoded record or an error, never a trap.

A small mutation check then broke the port in 6 ways, and 3 of them went unnoticed. Two were gaps in the Rust tests as well: the order of hard links, and the logical size after a size conflict. The third was a gap in a new test. Blood now has checks for all three.

`blood test --engine vm` runs 28 of the 41 tests without LLVM. It refuses the other 13 because they need native execution.

## Comparing the output

| Scan | Nodes | Differences |
|---|---:|---:|
| Small volume | 393 | 0 |
| Small volume, one folder, given in different letter case | 10 | 0 |
| Large volume | 120,423 | 0 |
| Large volume, one folder, given in different letter case | 301 | 0 |

- All node fields and the header are compared. Node order and `elapsed_seconds` are not.
- Two versions can agree and both be wrong, so logical sizes were also checked against Windows: 341 files on the small volume and 120,001 on the large one matched in both outputs. Two names with unpaired surrogates could not be looked up from Node. Allocated sizes were not checked this way.
- The first version of that check had two mistakes: it expected absolute paths, and it treated the junction in the tree as an error. The check was fixed. The scanner was not changed.

## Measurements

Ten release runs of each version per volume, with the order swapped every round. Milliseconds, median (min–max).

| Large volume | Rust | Blood |
|---|---:|---:|
| `mft_read` | 319.3 (308.6–341.4) | 358.6 (305.2–518.0) |
| `parse` | 63.2 (58.5–71.0) | 45.3 (34.3–65.0) |
| `tree` | 16.0 (10.4–17.6) | 11.6 (9.5–15.6) |
| `aggregation` | 0.66 (0.58–1.14) | 0.90 (0.64–1.53) |
| **whole scan** | **398.9 (381.0–431.2)** | **416.0 (349.6–600.1)** |

| Small volume | Rust | Blood |
|---|---:|---:|
| `mft_read` | 0.89 (0.76–1.03) | 0.83 (0.73–1.05) |
| `parse` | 0.34 (0.27–0.39) | 0.30 (0.25–0.51) |
| `tree` | 0.65 (0.52–0.74) | 0.55 (0.46–0.79) |
| `aggregation` | 0.53 (0.44–0.82) | 0.44 (0.38–0.74) |
| **whole scan** | **2.43 (2.05–2.92)** | **2.19 (1.87–2.87)** |

- On the large volume Rust was faster in 7 of 10 pairs and Blood in 3. Blood's median is 4% higher, and the ranges overlap.
- `parse` and `tree` were faster in Blood in all 10 pairs on the large volume.
- `mft_read` takes 80% of the Rust scan and 86% of the Blood scan. It is mostly time inside Windows calls.

The raw numbers are in [`results/runs.csv`](results/runs.csv) and [`results/summary.csv`](results/summary.csv). They use a decimal comma. The other files in `results` hold the output of `compare.mjs`.

These figures describe the two programs, not the two languages:

| | Rust | Blood |
|---|---:|---:|
| Executable, bytes | 2,179,792 | 379,392 |
| Clean build, median of 3, seconds | 5.08 | 4.07 |
| Lines without tests | 2,252 | 1,705 |
| Lines of tests | 954 | 918 |

The Rust executable and build time include the whole FileHarbor interface. The Rust lines come from the five files in the first table and include raw reading, cancellation and window startup.

The five Rust files contain 22 uses of `unsafe`. The port does not use `std.Unsafe`. It still makes 12 calls to 11 Win32 functions, all in `volume.blood`, and Blood does not mark `extern service` calls as unsafe. Memory use was not compared.

## Where Blood helped

- `record.blood` and its 6 ported tests passed on the first build.
- `needs { Win32 }` shows in every signature that can reach Windows, which made it easy to keep FFI in one module.
- File handles are a `linear struct`, so the compiler refuses code that forgets to close one.
- Bounds and overflow checks stay on in release builds. Damaged records never caused a trap in the tests.
- The hint for `service_wiring` gave the right fix straight away.

## Where it got in the way

The journal kept during the work has 8 compile errors. All had a simple fix. Two were wrong guesses about the API: `.to_u64()` on a `u64`, and `std.ascii.is_alpha`, which does not exist. The other six are in the [README](README.md#workarounds). Each was reduced to a few lines and checked again on 0.0.22.

While these instructions were being tested, `blood build` turned out to fail in folders with long paths. The [known issues](README.md#known-issues) describe it.

A native build on Windows also needs Clang, LLD, the MSVC libraries and the Windows SDK from elsewhere.

## Not verified

- Why `parse` and `tree` were faster. AVX2 and the simpler hash are possible reasons, but neither was measured separately.
- Why Blood's `mft_read` varied more. It may be background load.
- How either version behaves on a live system volume in this comparison. Both volumes were synthetic and did not change.

## Repeat the comparison

Set up the tools and build the port as in the [README](README.md#build). Then build the reference from the repository root. This needs Rust 1.92.0 for `x86_64-pc-windows-gnu`:

```powershell
git clone https://github.com/Mr-sanabi/FileHarbor.git .tools\FileHarbor
git -C .tools\FileHarbor checkout d8b02394245d4fbb04a6979cefa2aa2b4a186abf
cargo build --release --locked --manifest-path .tools\FileHarbor\rust-native\Cargo.toml --target-dir .tools\rust-target
```

In an elevated PowerShell, create the volumes, compare the output and take the measurements:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run-all.ps1
```

The script creates `small.vhdx` and `large.vhdx` in `out`, fills them and mounts them read-only. The FileHarbor window opens and closes 20 times during the measurements. The results and a log go to `out`.

Check the sizes against Windows. This does not need administrator rights:

```powershell
node scripts\verify-fixture.mjs
```

Unmount and delete both volumes, in an elevated PowerShell. Do this after restarting Windows too, because the volumes do not stay mounted:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\make-volumes.ps1 -Remove
```
