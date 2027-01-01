#!/bin/bash
# Build + wrap as .app + launch
set -e
cd "$(dirname "$0")/.."
# Local reboots supply the built executable. Packages always use release.
binary=.build/release/Modulr
if [ -z "${MODULR_BUILT:-}" ]; then
  swift build -c release
elif [ "${1:-}" = --install ] && [ -n "${2:-}" ]; then
  binary="$2"
fi
APP=".build/Modulr.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$binary" "$APP/Contents/MacOS/Modulr"
ICON_SRC="Modulr/Resources/Modulr.icns"
if [ ! -f "$ICON_SRC" ] || [ "Modulr/Resources/modulr.svg" -nt "$ICON_SRC" ]; then
  ./scripts/make-icon.swift Modulr/Resources/modulr.svg "$ICON_SRC"
fi
cp "$ICON_SRC" "$APP/Contents/Resources/Modulr.icns"

# Bundle Python toolkit (analyze.py + modulr/ package) for runtime discovery.
mkdir -p "$APP/Contents/Resources/scripts"
cp scripts/analyze.py "$APP/Contents/Resources/scripts/analyze.py"
rsync -a --exclude '__pycache__' scripts/modulr/ "$APP/Contents/Resources/scripts/modulr/"

MUTAGEN_DIR="$(python3 -c 'import mutagen, os; print(os.path.dirname(mutagen.__file__))' 2>/dev/null || true)"
if [ -n "$MUTAGEN_DIR" ] && [ -d "$MUTAGEN_DIR" ]; then
  rsync -a --exclude '__pycache__' "$MUTAGEN_DIR" "$APP/Contents/Resources/scripts/"
fi
# MODULR_VERSION names the version; without it, the latest release's.
VERSION="${MODULR_VERSION:-$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null | sed 's/^v//')}"
VERSION="${VERSION:-1.0}"
# The oldest macOS the package builds for.
MACOS_MIN="$(sed -nE 's/.*\.macOS\(\.v([0-9]+)\).*/\1/p' Package.swift)"
[ -n "$MACOS_MIN" ] || { echo "No macOS platform found in Package.swift." >&2; exit 1; }
# SwiftPM stamps the binary as built with the oldest macOS's SDK, and macOS then draws
# every control in that era's style. Stamp the SDK it was really built with.
BINARY="$APP/Contents/MacOS/Modulr"
xcrun vtool -set-build-version macos "$MACOS_MIN.0" "$(xcrun --show-sdk-version)" -replace -output "$BINARY" "$BINARY"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Modulr</string>
  <key>CFBundleExecutable</key><string>Modulr</string>
  <key>CFBundleDisplayName</key><string>Modulr</string>
  <key>CFBundleIconFile</key><string>Modulr</string>
  <key>CFBundleIdentifier</key><string>com.fromlost.modulr</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>LSMinimumSystemVersion</key><string>$MACOS_MIN.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 fromlost</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Audio File</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>public.mp3</string>
        <string>public.mpeg-4-audio</string>
        <string>com.apple.m4a-audio</string>
        <string>public.aiff-audio</string>
        <string>com.microsoft.waveform-audio</string>
        <string>public.aac-audio</string>
        <string>org.xiph.flac</string>
        <string>public.audio</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
EOF
# Keep local installs on the same signing identity across rebuilds.
SIGN_ID="${MODULR_SIGN_IDENTITY:-}"
if [ -z "$SIGN_ID" ] && [ "${1:-}" != --package ]; then
  if security find-identity -p codesigning | grep -Fq '"Modulr Local Signing"'; then
    SIGN_ID="Modulr Local Signing"
  else
    echo "Modulr Local Signing unavailable. macOS may ask for access again after rebuilds." >&2
  fi
fi
xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep --sign "${SIGN_ID:--}" "$APP"
codesign --verify --deep --strict "$APP"

case "${1:-}" in
  --install)
    rm -rf /Applications/Modulr.app
    cp -R "$APP" /Applications/Modulr.app
    xattr -cr /Applications/Modulr.app 2>/dev/null || true
    codesign --verify --deep --strict /Applications/Modulr.app
    open /Applications/Modulr.app
    ;;
  --package)
    ;;
  *)
    open "$APP"
    ;;
esac
