#!/bin/bash
# setup
# Checks and installs local build and analysis dependencies.

set -euo pipefail

if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew required — install from https://brew.sh, then re-run."
  exit 1
fi

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Xcode command line tools required. Run: xcode-select --install, then re-run."
  exit 1
fi

packages=(librosa mutagen essentia pyrekordbox coolname faker faker-music)
check_dependencies() {
  local cand module
  missing=()
  command -v ffmpeg >/dev/null || missing+=(ffmpeg)
  for cand in $("$(dirname "$0")/brew-pythons.sh"); do
    if "$cand" -I -c 'import importlib.util as u, sys; sys.exit(u.find_spec("essentia") is None)'; then
      for module in $("$cand" -I -c '
import importlib.util, sys
for name in sys.argv[1:]:
    if importlib.util.find_spec(name.replace("-", "_")) is None:
        print(name)
' numpy madmom "${packages[@]}"); do
        missing+=("$module")
      done
      return
    fi
  done
  missing+=("Python with essentia")
}

if [ "${1:-}" = --check ]; then
  check_dependencies
  [ "${#missing[@]}" -gt 0 ] || exit 0
  echo "Missing runtime dependencies: ${missing[*]}"
  read -r -p "Install Modulr's runtime dependencies with Homebrew and pip? [y/N] " answer || exit 1
  case "$answer" in
    y|Y|yes|YES|Yes) ;;
    *) echo "Build cancelled."; exit 1 ;;
  esac
  if [ "${missing[*]}" = ffmpeg ]; then
    brew install ffmpeg
    command -v ffmpeg >/dev/null
    exit
  fi
fi

brew install python ffmpeg

PY=""
for cand in $("$(dirname "$0")/brew-pythons.sh"); do
  if "$cand" -m pip install --break-system-packages essentia >/dev/null 2>&1; then
    PY="$cand"
    break
  fi
done
if [ -z "$PY" ]; then
  echo "No installed Homebrew Python has essentia wheels. Install an older python@3.x with brew, then re-run."
  exit 1
fi

PIP="$PY -m pip install --break-system-packages"
$PIP cython numpy
# madmom 0.16.1 on PyPI imports Cython without declaring a build dependency.
if [ "${1:-}" != --check ] || ! "$PY" -I -c 'import madmom' 2>/dev/null; then
  $PIP "madmom @ git+https://github.com/CPJKU/madmom"
fi
$PIP "${packages[@]}"

if [ "${1:-}" = --check ]; then
  check_dependencies
  [ "${#missing[@]}" -eq 0 ] || { echo "Still missing: ${missing[*]}"; exit 1; }
  exit 0
fi

echo "Dependencies installed into $PY."

APP_ID="com.fromlost.modulr"
SOCKSEEK_REPO="fiso64/sockseek"
BREW_BIN="$(brew --prefix)/bin"

rekordbox_app="$(mdfind "kMDItemCFBundleIdentifier == 'com.pioneerdj.rekordboxdj'" 2>/dev/null | head -1)"
if defaults read "$APP_ID" modulr.rekordboxEnabled >/dev/null 2>&1; then
  echo "rekordbox sync left as set in Modulr > Settings."
elif [ -n "$rekordbox_app" ]; then
  echo "rekordbox found at $rekordbox_app; sync is on."
  defaults write "$APP_ID" modulr.rekordboxEnabled -bool true
else
  echo "rekordbox not found. Sync can be switched on later in Modulr > Settings."
  defaults write "$APP_ID" modulr.rekordboxEnabled -bool false
fi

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

if [ "$(defaults read "$APP_ID" modulr.sockseekEnabled 2>/dev/null || echo 1)" = 0 ]; then
  echo "Sockseek is switched off in Modulr > Settings; skipping it."
else
  latest_tag="$(curl -fsSL "https://api.github.com/repos/$SOCKSEEK_REPO/releases/latest" 2>/dev/null \
    | "$PY" -c 'import json, sys; print(json.load(sys.stdin)["tag_name"])' 2>/dev/null || true)"

  current=""
  for dir in /opt/homebrew/bin /usr/local/bin; do
    if [ -x "$dir/sockseek" ]; then current="$dir/sockseek"; break; fi
  done

  target="${current:-$BREW_BIN/sockseek}"
  [ -w "$(dirname "$target")" ] || target="$BREW_BIN/sockseek"

  have=""
  [ -z "$current" ] || have="$("$current" --version 2>/dev/null || echo unknown)"

  if [ -z "$latest_tag" ]; then
    echo "Could not reach GitHub for the latest Sockseek release; skipping the download."
  elif [ "v$have" = "$latest_tag" ]; then
    echo "Sockseek $have is up to date at $current."
  elif [ ! -w "$(dirname "$target")" ]; then
    echo "No writable folder for Sockseek; copy the binary to $target by hand."
  else
    install_sockseek "$target" "$latest_tag"
  fi
fi

echo "Run: bash scripts/run.sh --install"
