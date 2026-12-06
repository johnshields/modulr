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
# madmom from source: the 0.16.1 release on PyPI imports Cython in setup.py
# without declaring it as a build requirement, so it cannot build.
$PIP "madmom @ git+https://github.com/CPJKU/madmom"
$PIP librosa mutagen essentia pyrekordbox

echo "Dependencies installed into $PY."

# Integrations: each is on unless the user says no. The answers go into
# Modulr's settings (AppFeatures.swift) and can be changed later in
# Modulr > Settings. Without a terminal both stay on and nothing downloads.
APP_ID="com.fromlost.modulr"
SOCKSEEK_REPO="fiso64/sockseek"
BREW_BIN="$(brew --prefix)/bin"

# yes/no question; Enter takes the default (Y or N).
ask() {
  local question="$1" default="$2" hint reply
  [ "$default" = Y ] && hint="[Y/n]" || hint="[y/N]"
  if [ ! -t 0 ]; then [ "$default" = Y ]; return; fi
  read -r -p "$question $hint " reply
  reply="${reply:-$default}"
  [[ "$reply" =~ ^[Yy]$ ]]
}

enable() {
  defaults write "$APP_ID" "$1" -bool "$2"
}

# rekordbox: Modulr reads and writes its library through pyrekordbox.
rekordbox_app="$(mdfind "kMDItemCFBundleIdentifier == 'com.pioneerdj.rekordboxdj'" 2>/dev/null | head -1)"
if [ -n "$rekordbox_app" ]; then
  echo "rekordbox found at $rekordbox_app."
  rekordbox_default=Y
else
  echo "rekordbox not found. Sync can be switched on later in Modulr > Settings."
  rekordbox_default=N
fi
if ask "Enable rekordbox sync (playlists, renamed files, converted cues)?" "$rekordbox_default"; then
  enable modulr.rekordboxEnabled true
else
  enable modulr.rekordboxEnabled false
fi

# Sockseek: the Soulseek downloader behind the Seek screen, shipped as a
# per-architecture binary on its GitHub releases.
install_sockseek() {
  local target="$1" tag="$2" arch tmp dir
  local -a run=()
  case "$(uname -m)" in
    arm64) arch="osx-arm64" ;;
    x86_64) arch="osx-x64" ;;
    *) echo "No Sockseek build for $(uname -m)."; return 1 ;;
  esac
  # install swaps the binary in through a temporary file beside it, so a
  # folder the user cannot write to (a root-owned /usr/local/bin) needs sudo.
  # sudo is only used on a yes; without one nothing is downloaded.
  dir="$(dirname "$target")"
  if [ ! -w "$dir" ]; then
    if ! ask "$dir is not writable. Use sudo to install Sockseek there?" N; then
      echo "Sockseek not installed. Re-run just install to try again, or copy it to $target by hand."
      return 0
    fi
    run=(sudo)
  fi
  tmp="$(mktemp -d)"
  curl -fsSL "https://github.com/$SOCKSEEK_REPO/releases/download/$tag/sockseek_${tag#v}_$arch.tar.gz" \
    | tar -xz -C "$tmp" sockseek
  ${run[@]+"${run[@]}"} install -m 755 "$tmp/sockseek" "$target"
  rm -rf "$tmp"
  echo "Sockseek $("$target" --version) installed at $target."
}

if ask "Enable Sockseek (Seek screen and Soulseek downloads)?" Y; then
  enable modulr.sockseekEnabled true
  latest_tag="$(curl -fsSL "https://api.github.com/repos/$SOCKSEEK_REPO/releases/latest" 2>/dev/null \
    | "$PY" -c 'import json, sys; print(json.load(sys.stdin)["tag_name"])' 2>/dev/null || true)"

  # Same lookup order as SockseekRunner.swift, so an existing copy is updated in place.
  current=""
  for dir in "$BREW_BIN" /opt/homebrew/bin /usr/local/bin; do
    if [ -x "$dir/sockseek" ]; then current="$dir/sockseek"; break; fi
  done

  if [ -z "$latest_tag" ]; then
    echo "Could not reach GitHub for the latest Sockseek release; skipping the download."
  elif [ -n "$current" ]; then
    have="$("$current" --version 2>/dev/null || echo unknown)"
    if [ "v$have" = "$latest_tag" ]; then
      echo "Sockseek $have is up to date at $current."
    elif [ -t 0 ] && ask "Update Sockseek $have to ${latest_tag#v} at $current?" Y; then
      install_sockseek "$current" "$latest_tag"
    fi
  elif [ -t 0 ]; then
    install_sockseek "$BREW_BIN/sockseek" "$latest_tag"
  else
    echo "Sockseek is not installed; re-run just install in a terminal to add it."
  fi
else
  enable modulr.sockseekEnabled false
fi

echo "Run: bash scripts/run.sh --install"
