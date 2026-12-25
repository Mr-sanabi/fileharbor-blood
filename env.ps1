# Current session only: . .\env.ps1
$tools = Join-Path $PSScriptRoot '.tools'
$env:BLOOD_CC = Join-Path $tools 'llvm\bin\clang.exe'
$env:PATH = (Join-Path $tools 'blood\bin') + ';' + (Join-Path $tools 'llvm\bin') + ';' + $env:PATH
$env:LIB = (@('crt\lib\x64', 'sdk\lib\ucrt\x64', 'sdk\lib\um\x64') | ForEach-Object { Join-Path $tools "winsdk\$_" }) -join ';'
