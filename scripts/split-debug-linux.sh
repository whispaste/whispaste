#!/usr/bin/env bash
# split-debug-linux.sh: moves the DWARF of every shared library in a stage
# into <debug-dir>/<name>.debug and strips the library, linked to its debug
# file through .gnu_debuglink.
#
# Usage: scripts/split-debug-linux.sh <lib-dir> <debug-dir>
set -euo pipefail

libs="${1:?usage: split-debug-linux.sh <lib-dir> <debug-dir>}"
debug="${2:?usage: split-debug-linux.sh <lib-dir> <debug-dir>}"
command -v objcopy >/dev/null || { echo "ERROR: objcopy not found (sudo apt install binutils)." >&2; exit 1; }

mkdir -p "$debug"
for so in "$libs"/*.so*; do
  [[ -f "$so" ]] || { echo "ERROR: no shared libraries in $libs" >&2; exit 1; }
  out="$debug/$(basename "$so").debug"
  objcopy --only-keep-debug "$so" "$out"
  objcopy --strip-unneeded "$so"
  objcopy --add-gnu-debuglink="$out" "$so"
done
