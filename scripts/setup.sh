#!/bin/bash
set -euo pipefail

if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew required — install from https://brew.sh, then re-run."
  exit 1
fi

# The app is built with swift build, which needs the command line tools.
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Xcode command line tools required. Run: xcode-select --install, then re-run."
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

echo "Dependencies installed into $PY."

# Sockseek: optional Soulseek downloader for the Seek screen, shipped as a
# per-architecture binary on its GitHub releases.
SOCKSEEK_REPO="fiso64/sockseek"
BREW_BIN="$(brew --prefix)/bin"

ask() {
  [ -t 0 ] || return 1
  read -r -p "$1 [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]]
}

install_sockseek() {
  local target="$1" tag="$2" arch tmp
  case "$(uname -m)" in
    arm64) arch="osx-arm64" ;;
    x86_64) arch="osx-x64" ;;
    *) echo "No Sockseek build for $(uname -m)."; return 1 ;;
  esac
  tmp="$(mktemp -d)"
  curl -fsSL "https://github.com/$SOCKSEEK_REPO/releases/download/$tag/sockseek_${tag#v}_$arch.tar.gz" \
    | tar -xz -C "$tmp" sockseek
  install -m 755 "$tmp/sockseek" "$target"
  rm -rf "$tmp"
  echo "Sockseek $("$target" --version) installed at $target."
}

latest_tag="$(curl -fsSL "https://api.github.com/repos/$SOCKSEEK_REPO/releases/latest" 2>/dev/null \
  | "$PY" -c 'import json, sys; print(json.load(sys.stdin)["tag_name"])' 2>/dev/null || true)"

# Same lookup order as SockseekRunner.swift, so an existing copy is updated in place.
current=""
for dir in "$BREW_BIN" /opt/homebrew/bin /usr/local/bin; do
  if [ -x "$dir/sockseek" ]; then current="$dir/sockseek"; break; fi
done

if [ -z "$latest_tag" ]; then
  echo "Could not reach GitHub for the latest Sockseek release; skipping it."
elif [ -n "$current" ]; then
  have="$("$current" --version 2>/dev/null || echo unknown)"
  if [ "v$have" = "$latest_tag" ]; then
    echo "Sockseek $have is up to date at $current."
  elif ask "Update Sockseek $have to ${latest_tag#v} at $current?"; then
    install_sockseek "$current" "$latest_tag"
  fi
elif ask "Install Sockseek ${latest_tag#v} for Soulseek downloads (optional)?"; then
  install_sockseek "$BREW_BIN/sockseek" "$latest_tag"
else
  echo "Skipped Sockseek. The Seek screen needs it; re-run just install to add it later."
fi

echo "Run: bash scripts/run.sh --install"
