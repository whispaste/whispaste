#!/usr/bin/env bash
# apply-whisper-patches.sh: applies native/whisper_patches/*.patch to the
# pinned whisper.cpp source, in name order (see BUILD.md). Idempotent: a patch
# that is already in the tree is skipped. One that neither applies nor is
# applied is an error, so no build silently ships without it.
#
# Usage: scripts/apply-whisper-patches.sh <whisper.cpp source dir>
set -euo pipefail

src="${1:?usage: apply-whisper-patches.sh <whisper.cpp source dir>}"
patches="$(cd "$(dirname "${BASH_SOURCE[0]}")/../native/whisper_patches" && pwd)"

for patch in "$patches"/*.patch; do
  [[ -f "$patch" ]] || { echo "ERROR: no patches in $patches" >&2; exit 1; }
  name="$(basename "$patch")"
  if git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
    echo "      patch already applied: $name"
  elif git -C "$src" apply --check "$patch"; then
    git -C "$src" apply "$patch"
    echo "      patch applied: $name"
  else
    echo "ERROR: $name does not apply to $src" >&2
    exit 1
  fi
done
