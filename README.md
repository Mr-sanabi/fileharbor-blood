# FileHarbor in Blood

A port of the [FileHarbor](https://github.com/Mr-sanabi/FileHarbor) disk scanner from Rust to [Blood](https://github.com/anomalyco/blood) 0.0.22. It reads the NTFS Master File Table (MFT) of a Windows volume, builds the folder tree with sizes, and writes the same JSON as the Rust version. A second program shows the tree in a window.

Details are in [REPORT.md](REPORT.md).

## Results

Full scan of a test volume with 120,001 files, in milliseconds. Median (min–max) of 10 release runs:

| Stage | Rust | Blood |
|---|---:|---:|
| Read the MFT | 319.3 (308.6–341.4) | 358.6 (305.2–518.0) |
| Parse and index | 63.2 (58.5–71.0) | 45.3 (34.3–65.0) |
| Build the tree | 16.0 (10.4–17.6) | 11.6 (9.5–15.6) |
| Aggregate | 0.66 (0.58–1.14) | 0.90 (0.64–1.53) |
| **Whole scan** | **398.9 (381.0–431.2)** | **416.0 (349.6–600.1)** |

The whole-scan ranges overlap, so these runs do not show a clear winner. Blood was faster at parsing and tree building in all 10 pairs of runs. Its MFT read times varied more; I don't know why.

**How it was measured:** both versions scanned the same VHDX volume, mounted read-only, and took turns going first. Each program timed the same stages itself. The machine was a Ryzen 7 7800X3D with 32 GB of RAM and Windows 11. The setups were not identical:

- Rust ran inside the FileHarbor desktop app with its window open. Blood ran as a console program.
- Blood keeps overflow checks in release builds and targets `x86-64-v3` (AVX2). Rust 1.92 used its default release profile: no overflow checks, baseline x86-64.

## How the match was checked

- `scripts/compare.mjs` compares every field of every node by path, ignoring node order and `elapsed_seconds`. It found **0 differences** in four scans: two whole volumes (393 and 120,423 nodes) and one folder on each.
- The small volume holds the hard cases: 300 hard links to one file, unpaired surrogates in names, sparse and compressed files, an alternate data stream and a junction.
- `scripts/verify-fixture.mjs` checked the file sizes in both outputs against Windows. All 120,342 files it could look up matched. It skipped two names with unpaired surrogates, which Node cannot represent.
- There are 41 tests. They include all 6 from Rust's `record.rs`, all 17 from `scan.rs`, and new ones for truncated and corrupted records.

## Build

You need:

- 64-bit Windows 10 or 11 on a CPU with AVX2
- Git and [Node.js](https://nodejs.org) 22.15 or newer
- 7 GB of free disk space
- a short path: 100 characters or fewer for the repository folder

In PowerShell:

```powershell
git clone https://github.com/Mr-sanabi/fileharbor-blood.git
cd fileharbor-blood
.\setup.ps1
.\build.ps1
```

`setup.ps1` downloads Blood 0.0.22, Clang and LLD 23.1.7, xwin 0.10.0, the MSVC libraries and the Windows SDK. Everything goes into `.tools` inside the repository. It asks you to accept Microsoft's license first; `-AcceptLicense` skips the question in CI.

`build.ps1` runs the checks, lint and all tests, then writes `out\fileharbor.exe`. For the window, run `.\build-gui.ps1` as well. It writes `out\fileharbor-gui.exe`.

If PowerShell refuses to run scripts, allow them for these two runs only:

```powershell
powershell -ExecutionPolicy Bypass -File .\setup.ps1
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

## Run

Reading the MFT needs administrator rights. The scanner opens the volume for reading only. In an elevated PowerShell:

```powershell
.\out\fileharbor.exe --scan-root C:\ --scan-json out\scan.json
```

The output lists the names and sizes of all files in the folder you scan. To repeat the comparison and the measurements, see [REPORT.md](REPORT.md#repeat-the-comparison).

## The window

```powershell
Start-Process .\out\fileharbor-gui.exe -Verb RunAs
```

Without administrator rights it opens too, and offers to restart when you start a scan. It has:

- the folder tree with sortable, resizable columns
- images and files with one extension, directly in the selected folder
- a search for duplicates, which compares SHA-256 hashes of the contents
- opening a file or showing it in Explorer
- a dark and a light theme

The code is in `gui` and has 31 tests of its own. It uses the same scanner: `build-gui.ps1` copies the scanner files into `gui\scanner` and adds the word `shareable` to the Windows service, so that a scan can run on a second thread. The measurements above are from the command-line program.

The first scan of a drive can take much longer than the next ones, because Windows then reads the MFT from the disk and not from its cache.

Compared with the FileHarbor application, the window has no:

- counters while it scans, only a moving line and the time
- Shell menu on the right mouse button, icons by file type, or tooltips on rows
- list of changed files, or horizontal scrolling

**Stop** frees the window at once, but the scanner finishes in the background, and the next scan waits for it.

## What is missing

- Raw MFT reading and the `--mft-reader` option. Only the `FSCTL_GET_NTFS_FILE_RECORD` path was ported.
- Cancelling a scan inside the scanner.

## Known issues

- `blood build` 0.0.22 fails in a deep folder. A fresh `blood new hello` project built with a root path of 124 characters and failed at 128 with `rejected emit: I/O errno 2` on a file under `.blood/store-main/k2-objects`. Long paths were turned off in Windows (`LongPathsEnabled = 0`), so the likely cause is the 260-character limit. This was not tested with long paths on. `setup.ps1` stops if the path is longer than 100 characters.
- Tested only with Blood 0.0.22, which `package.blood` pins. Blood 0.0.23 has not been tried.
- The output was compared with the Rust version only on two synthetic volumes. Scans of live drives finish, but their results were not compared.
- The window was tested only at 100% display scaling.
- Like the Rust version, it accepts only NTFS 3.x volumes with 512-byte sectors and clusters at least as large as an MFT record.
- Names are indexed with `std.Hash` and `std.Map`, which use no random seed. Specially chosen file names could slow a scan down. The Rust version uses a seeded hash.
- On the small volume the JSON lists nodes in a different order than Rust in 296 positions. The cause was not investigated.
- Allocated sizes match the Rust version but were not checked against Windows.

## Workarounds

Apart from the path length problem above, no compiler bugs turned up. These are the places where the first attempt was refused:

| Problem | What works |
|---|---|
| `ffi.md` describes `@ptr [T]`, which reads like a type. `root: @ptr [u16]` is a syntax error. | Put the attribute before the name: `@ptr root: [u16]` |
| `map.values_view_mut()[i].insert(...)` gives `invalid_inout_argument` | Bind the view to a local first |
| `fill(mut v.view_of_mut(), v.len())` gives `live_view` | Read the length into a local before the call |
| A closure type cannot name a concrete error, such as `fails { ScanError }` | Use a generic `fails E` |
| `main` cannot list an `extern service` in `needs` | Wrap its body in `provide { Win32 }` |
| `if s == S { a: 1 } { ... }` is a syntax error | Parenthesize the condition, as the style guide says. This port uses a local instead. |
| Windows `tar` could not unpack the LLVM `.tar.zst` | Decompress it with Node, as `setup.ps1` does |

## License

[MIT](LICENSE), the same as FileHarbor.
