# Git Bash counterpart of env.ps1: . scripts/env.sh
_fh="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -W)/.tools"
export BLOOD_CC="$_fh/llvm/bin/clang.exe"
export LIB="$_fh/winsdk/crt/lib/x64;$_fh/winsdk/sdk/lib/ucrt/x64;$_fh/winsdk/sdk/lib/um/x64"
export PATH="$(cygpath -u "$_fh")/blood/bin:$(cygpath -u "$_fh")/llvm/bin:$PATH"
