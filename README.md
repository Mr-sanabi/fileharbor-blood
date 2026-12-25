# FileHarbor in Blood

A port of the [FileHarbor](https://github.com/Mr-sanabi/FileHarbor) disk scanner from Rust to [Blood](https://github.com/anomalyco/blood) 0.0.22. It reads the NTFS Master File Table (MFT) of a Windows volume and shows what takes up space. There are two programs: a console scanner that writes the same JSON as the Rust version, and a window with the folder tree.

![The FileHarbor window with a scanned folder](docs/window.png)

*`≥` marks a total that is missing some data. Here the scanner skipped one item.*

## Results

Full scans of two test volumes, in milliseconds. Median (min–max) of 10 release runs:

| Volume | Rust | Blood |
|---|---:|---:|
| 120,001 files | 398.9 (381.0–431.2) | 416.0 (349.6–600.1) |
| 343 files | 2.43 (2.05–2.92) | 2.19 (1.87–2.87) |

The ranges overlap, so there is no clear winner. The setups were not identical either: Rust ran inside the FileHarbor application with its window open, and Blood ran as a console program with different compiler settings. The numbers were taken before this repository was reorganized and have not been updated. The conditions and the times of each stage are in the [report](docs/REPORT.md#measurements).

Both versions gave the same JSON in four scans, with 0 differences.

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

`build.ps1` downloads the Blood packages for the window, runs the checks, lint and all 72 tests, and writes `out\fileharbor.exe` and `out\fileharbor-gui.exe`.

If PowerShell refuses to run scripts, allow them for these two runs only:

```powershell
powershell -ExecutionPolicy Bypass -File .\setup.ps1
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

## Run

Reading the MFT needs administrator rights. The scanner opens the volume for reading only.

The window:

```powershell
Start-Process .\out\fileharbor-gui.exe -Verb RunAs
```

It opens without administrator rights too, and offers to restart when you start a scan. It has:

- the folder tree with sortable, resizable columns
- images and files with one extension, directly in the selected folder
- a search for duplicates, which compares SHA-256 hashes of the contents
- opening a file or showing it in Explorer
- a dark and a light theme

The console program, in an elevated PowerShell:

```powershell
.\out\fileharbor.exe --scan-root C:\ --scan-json out\scan.json
```

The output lists the names and sizes of all files in the folder you scan.

The first scan of a drive can take much longer than the next ones, because Windows then reads the MFT from the disk and not from its cache.

## Limitations

- Only NTFS 3.x volumes with 512-byte sectors and clusters at least as large as an MFT record, like the Rust version.
- A scan cannot be cancelled. **Stop** frees the window at once, but the scanner finishes in the background, and the next scan waits for it.
- No raw MFT reading and no `--mft-reader` option. Only the `FSCTL_GET_NTFS_FILE_RECORD` path was ported.
- Compared with the FileHarbor application, the window has no counters while it scans, Shell menu on the right mouse button, icons by file type, tooltips on rows, list of changed files, or horizontal scrolling.
- The window was tested only at 100% display scaling.
- The output was compared with the Rust version only on two synthetic volumes. Scans of live drives finish, but their results were not compared.
- The build fails in a deep folder. `setup.ps1` stops if the path is longer than 100 characters.

More in the [report](docs/REPORT.md): how the match was checked, all measurements, [known issues](docs/REPORT.md#known-issues) and how to repeat the comparison.

## License

[MIT](LICENSE), the same as FileHarbor.
