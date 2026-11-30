#!/bin/bash
set -euo pipefail

if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew required — install from https://brew.sh, then re-run."
  exit 1
fi

brew install python ffmpeg

# Newest Homebrew python@3.x that essentia has wheels for. Matches the
# interpreter PythonRunner.swift discovers at launch.
PY=""
for v in $(ls -d "$(brew --prefix)"/opt/python@3.* 2>/dev/null | sed 's/.*python@//' | sort -t. -k1,1nr -k2,2nr); do
  cand="$(brew --prefix)/opt/python@$v/bin/python$v"
  [ -x "$cand" ] || continue
  if "$cand" -m pip install --break-system-packages essentia >/dev/null 2>&1; then
    PY="$cand"
    break
  fi
done
if [ -z "$PY" ]; then
  echo "No installed Homebrew Python has essentia wheels. Install an older one (e.g. brew install python@3.14), then re-run."
  exit 1
fi

PIP="$PY -m pip install --break-system-packages"
$PIP cython numpy
$PIP madmom librosa mutagen essentia pyrekordbox

echo "Dependencies installed into $PY. Run: bash scripts/run.sh --install"
