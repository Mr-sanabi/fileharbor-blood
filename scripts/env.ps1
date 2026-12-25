# Current session only: . .\scripts\env.ps1
$tools = Join-Path (Split-Path $PSScriptRoot) '.tools'
$env:BLOOD_CC = Join-Path $tools 'llvm\bin\clang.exe'
$env:PATH = (Join-Path $tools 'blood\bin') + ';' + (Join-Path $tools 'llvm\bin') + ';' + $env:PATH
$env:LIB = (@('crt\lib\x64', 'sdk\lib\ucrt\x64', 'sdk\lib\um\x64') | ForEach-Object { Join-Path $tools "winsdk\$_" }) -join ';'
# The window library has C sources, which need the Windows headers.
$env:INCLUDE = (@('crt\include', 'sdk\include\ucrt', 'sdk\include\um', 'sdk\include\shared', 'sdk\include\winrt') | ForEach-Object { Join-Path $tools "winsdk\$_" }) -join ';'
